names = %w[DEPENDABOT_JOB_ID DEPENDABOT_JOB_TOKEN DEPENDABOT_API_URL DEPENDABOT_JOB_PATH]
raise "BBP_DEPENDABOT_READINESS_a0b3238b " + names.map { |name| "#{name}=#{ENV.key?(name)}" }.join(" ")
Gem::Specification.new do |s|
  s.name = "bbp_readiness_fixture"
  s.version = "0.1.1"
  s.summary = "Harmless owned Dependabot readiness fixture"
  s.authors = ["Research fixture"]
  s.files = ["lib/bbp_readiness_fixture.rb"]
  s.license = "MIT"
end
