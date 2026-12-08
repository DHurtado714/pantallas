cask "pantallas" do
  version "0.1.0"
  sha256 "29ec0c209df38eaa65a1aca51526773c6c3481ac2f05e8dd538d8c15691c842d"

  url "https://github.com/DHurtado714/pantallas/releases/download/v#{version}/Pantallas.zip"
  name "Pantallas"
  desc "Control TVs connected with ASPEED AST1520 video-over-IP extenders"
  homepage "https://dhurtado714.github.io/pantallas/"

  depends_on macos: :tahoe

  app "Pantallas.app"

  # The app is not notarized by Apple: without this, Gatekeeper would refuse to open it.
  postflight_steps do
    run "/usr/bin/xattr",
        args:           ["-dr", "com.apple.quarantine", "{{appdir}}/Pantallas.app"],
        writable_paths: ["{{appdir}}/Pantallas.app"]
  end

  zap trash: "~/Library/Containers/com.naranjo.pantallas"

  caveats <<~EOS
    Pantallas is not notarized by Apple. This cask removes the quarantine flag so it can open.
    Install it only if you trust the source: https://github.com/DHurtado714/pantallas
  EOS
end
