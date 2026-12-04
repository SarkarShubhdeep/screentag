# Copy this file to Formula/screentag.rb in the SarkarShubhdeep/homebrew-tap repo.
# After tagging a release, update `url` and `sha256` (see "Releasing" in README.md).
class Screentag < Formula
  desc "Flash a label when your mouse moves to another screen or desktop"
  homepage "https://github.com/SarkarShubhdeep/screentag"
  url "https://github.com/SarkarShubhdeep/screentag/archive/refs/tags/v0.3.0.tar.gz"
  sha256 "3daa1b79650bee98092bbc42e74d1cb323ae17f88762d233f3621e027f794e1d"
  head "https://github.com/SarkarShubhdeep/screentag.git", branch: "main"

  depends_on macos: :sonoma

  def install
    system "swift", "build", "--disable-sandbox", "-c", "release"
    bin_path = Utils.safe_popen_read("swift", "build", "--disable-sandbox", "-c", "release", "--show-bin-path").chomp
    bin.install "#{bin_path}/screentag"
  end

  service do
    run [opt_bin/"screentag", "run"]
    keep_alive successful_exit: false
    process_type :interactive
    log_path var/"log/screentag.log"
    error_log_path var/"log/screentag.log"
  end

  def caveats
    <<~EOS
      Start screentag now and at every login:
        brew services start screentag

      Then label your screens:
        screentag list
        screentag profile new office "work 1" "work 2" home
    EOS
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/screentag version")
  end
end
