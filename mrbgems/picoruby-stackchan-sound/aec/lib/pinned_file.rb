require 'digest'
require 'fileutils'
require 'open3'

module PinnedFile
  class Error < StandardError; end

  module_function

  def fetch(url, sha256, into)
    path = File.join(into, sha256[0, 12], File.basename(url))
    return path if File.file?(path) && Digest::SHA256.file(path).hexdigest == sha256
    FileUtils.mkdir_p(File.dirname(path))
    part = "#{path}.part"
    out, status = Open3.capture2e('curl', '-fsSL', '--retry', '3', '-o', part, url)
    raise Error, "#{url}: #{out}" unless status.success? && File.file?(part)
    got = Digest::SHA256.file(part).hexdigest
    raise Error, "#{url} has sha256 #{got}, expected #{sha256}" unless got == sha256
    File.rename(part, path)
    path
  ensure
    FileUtils.rm_f(part) if part
  end
end
