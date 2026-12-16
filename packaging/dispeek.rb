cask "dispeek" do
  version "@VERSION@"
  sha256 "@SHA256@"

  url "https://github.com/tangheng05/dispeek/releases/download/v#{version}/Dispeek.zip"
  name "dispeek"
  desc "Menu bar resolution, HiDPI and brightness control for external monitors"
  homepage "https://github.com/tangheng05/dispeek"

  depends_on arch: :arm64
  depends_on macos: :tahoe

  app "Dispeek.app"
  binary "#{appdir}/Dispeek.app/Contents/MacOS/DispeekApp", target: "dispeek"

  # The app isn't notarized; this skips the "Open Anyway" step.
  postflight_steps do
    run "/usr/bin/xattr",
        args:           ["-dr", "com.apple.quarantine", "/Applications/Dispeek.app"],
        must_succeed:   false,
        writable_paths: ["Dispeek.app"],
        writable_base:  :appdir
  end

  uninstall quit: "io.github.tangheng05.dispeek"

  zap trash: [
    "~/Library/Application Support/dispeek",
    "~/Library/Preferences/io.github.tangheng05.dispeek.plist",
  ]
end
