# frozen_string_literal: true

module FixtureHelpers
  FIXTURES = File.expand_path("../fixtures", __dir__)

  def fixture(path)
    File.read(File.join(FIXTURES, path), encoding: "UTF-8")
  end
end
