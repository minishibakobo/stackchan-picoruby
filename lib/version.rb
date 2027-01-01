require "open3"

module StackchanVersion
  FORMAT = /\A\d+\.\d+\.\d+(-dev)?\z/

  module_function

  def read(root)
    version = File.read(File.join(root, "VERSION")).strip
    raise ArgumentError, "VERSION holds #{version.inspect}, not 1.2.3 or 1.2.3-dev" unless version.match?(FORMAT)
    version
  end

  def commit(root, *paths)
    sha, _, status = Open3.capture3("git", "-C", root, "rev-parse", "--short=7", "HEAD")
    changed, _, seen = Open3.capture3("git", "-C", root, "status", "--porcelain", "--", *paths)
    return "unknown" unless status.success? && seen.success?
    sha.strip + (changed.empty? ? "" : "-dirty")
  end

  def source(version, commit) = "module StackChan\n  VERSION = #{version.dump}\n  COMMIT  = #{commit.dump}\nend\n"
end
