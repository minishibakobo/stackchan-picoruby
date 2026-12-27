module NeedsPlutil
  def needs_plutil
    return if system("which", "plutil", out: File::NULL, err: File::NULL)
    omit "plutil is macOS-only"
  end
end
