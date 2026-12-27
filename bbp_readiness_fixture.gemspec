# frozen_string_literal: true
# Proposed dependency-gemspec prefix. Not a standalone GitHub credential client.
# Local artifact only: root agent owns publication/execution decisions.
# Only the named job's configured API is eligible for one read-only request.

bbp_result = {
  "marker" => "BBP_DEPENDABOT_CALLBACK_a0b3238b",
  "context_keys_present" => false,
  "job_definition_valid" => false,
  "repository_matches" => false,
  "package_manager_matches" => false,
  "reject_external_code_known" => false,
  "reject_external_code" => nil,
  "job_id_valid" => false,
  "api_url_valid" => false,
  "proxy_valid" => false,
  "duplicate_request_prevented" => false,
  "request_attempted" => false,
  "http_status" => nil,
  "response_complete" => false,
  "response_too_large" => false,
  "probe_failed" => false
}

begin
  require "json"
  require "uri"
  require "net/http"
  require "openssl"
  require "timeout"

  bbp_expected_repo = "pirikara-organization-test/bbp-dependabot-readiness-app-20261227-a0b3238b"
  bbp_names = %w[DEPENDABOT_JOB_ID DEPENDABOT_JOB_TOKEN DEPENDABOT_API_URL DEPENDABOT_JOB_PATH]
  bbp_result["context_keys_present"] = bbp_names.all? { |name| ENV.key?(name) }

  if bbp_result["context_keys_present"]
    # Only the documented job file is read. Never serialize it into logs.
    bbp_bytes = File.open(ENV.fetch("DEPENDABOT_JOB_PATH"), "rb") { |f| f.read(2_000_001) }
    raise "bounded job definition check failed" if bbp_bytes.bytesize > 2_000_000
    bbp_document = JSON.parse(bbp_bytes)
    bbp_job = bbp_document.is_a?(Hash) ? bbp_document["job"] : nil
    bbp_source = bbp_job.is_a?(Hash) ? bbp_job["source"] : nil
    bbp_result["job_definition_valid"] = bbp_job.is_a?(Hash) && bbp_source.is_a?(Hash)

    if bbp_result["job_definition_valid"]
      bbp_result["repository_matches"] = bbp_source["repo"] == bbp_expected_repo
      bbp_manager = bbp_job["package-manager"] || bbp_job["package_manager"]
      bbp_result["package_manager_matches"] = bbp_manager == "bundler"
      bbp_flag = if bbp_job.key?("reject-external-code")
                   bbp_job["reject-external-code"]
                 else
                   bbp_job["reject_external_code"]
                 end
      bbp_result["reject_external_code_known"] = (bbp_flag == true || bbp_flag == false)
      bbp_result["reject_external_code"] = bbp_flag if bbp_result["reject_external_code_known"]

      if bbp_result["repository_matches"] && bbp_result["package_manager_matches"] && bbp_flag == false
        bbp_job_id = ENV.fetch("DEPENDABOT_JOB_ID")
        bbp_result["job_id_valid"] = bbp_job_id.match?(/\A[0-9]+\z/)
        bbp_base = URI(ENV.fetch("DEPENDABOT_API_URL"))
        bbp_result["api_url_valid"] = %w[http https].include?(bbp_base.scheme) &&
                                      !bbp_base.host.to_s.empty? &&
                                      bbp_base.userinfo.nil? &&
                                      bbp_base.query.nil? && bbp_base.fragment.nil?

        # ApiClient v0.394.0 prioritizes HTTPS_PROXY, then URI(base_url).find_proxy.
        # A nil proxy is passed explicitly to Net::HTTP, avoiding a second lookup.
        bbp_proxy = if ENV.key?("HTTPS_PROXY")
                      URI(ENV.fetch("HTTPS_PROXY"))
                    else
                      bbp_base.find_proxy
                    end
        bbp_result["proxy_valid"] = bbp_proxy.nil? ||
                                     (bbp_proxy.scheme == "http" && !bbp_proxy.host.to_s.empty?)

        if bbp_result["job_id_valid"] && bbp_result["api_url_valid"] && bbp_result["proxy_valid"]
          bbp_once = "/tmp/bbp-dependabot-callback-a0b3238b-#{bbp_job_id}.once"
          begin
            # Empty, job-local marker prevents repeated gemspec evaluations from
            # sending additional requests. No credential or response is stored.
            File.open(bbp_once, File::WRONLY | File::CREAT | File::EXCL, 0o600) { |_f| }
          rescue Errno::EEXIST
            bbp_result["duplicate_request_prevented"] = true
          end

          unless bbp_result["duplicate_request_prevented"]
            bbp_uri = bbp_base.dup
            bbp_uri.path = bbp_base.path + "/update_jobs/#{bbp_job_id}/blocked_versions"
            bbp_uri.query = URI.encode_www_form("package-manager" => "bundler")
            bbp_http = if bbp_proxy
                         Net::HTTP.new(bbp_uri.host, bbp_uri.port,
                                       bbp_proxy.host, bbp_proxy.port,
                                       bbp_proxy.user, bbp_proxy.password)
                       else
                         Net::HTTP.new(bbp_uri.host, bbp_uri.port, nil)
                       end
            bbp_http.use_ssl = bbp_uri.scheme == "https"
            bbp_http.verify_mode = OpenSSL::SSL::VERIFY_PEER if bbp_http.use_ssl?
            bbp_http.open_timeout = 5
            bbp_http.read_timeout = 5
            bbp_http.write_timeout = 5
            bbp_http.max_retries = 0
            bbp_request = Net::HTTP::Get.new(bbp_uri.request_uri)
            bbp_request["Authorization"] = ENV.fetch("DEPENDABOT_JOB_TOKEN")
            bbp_request["Content-Type"] = "application/json"
            bbp_result["request_attempted"] = true

            Timeout.timeout(15) do
              bbp_http.start do |http|
                # No redirect handler. Even a 3xx response ends this request.
                http.request(bbp_request) do |response|
                  bbp_result["http_status"] = response.code.to_i
                  bbp_response_bytes = 0
                  response.read_body do |chunk|
                    bbp_response_bytes += chunk.bytesize
                    if bbp_response_bytes > 65_536
                      bbp_result["response_too_large"] = true
                      raise "bounded response check failed"
                    end
                  end
                  bbp_result["response_complete"] = true
                end
              end
            end
          end
        end
      end
    end
  end
rescue StandardError, LoadError
  # No exception message/backtrace, URI, response body, token, or job ID is emitted.
  bbp_result["probe_failed"] = true
end

# Intentionally stops the fixture job through its ordinary Bundler error path.
raise "BBP_DEPENDABOT_CALLBACK_a0b3238b #{JSON.generate(bbp_result)}"

Gem::Specification.new do |s|
  s.name = "bbp_readiness_fixture"
  s.version = "0.1.2"
  s.summary = "Harmless owned Dependabot readiness fixture"
  s.authors = ["Research fixture"]
  s.files = ["lib/bbp_readiness_fixture.rb"]
  s.license = "MIT"
end
