cask 'mc-vector-native' do
  version "0.0.1"
  sha256 "3f32da0ff64e181dd361334d0698eade25d298dfc31eb24099b12b73db0ddf7a"

  url "https://github.com/tukuyomil032/MC-Vector/releases/download/native-v#{version}/MC-Vector_Native_#{version}.zip"
  name 'MC-Vector Native'
  desc 'Native SwiftUI edition of the Minecraft server management app'
  homepage 'https://github.com/tukuyomil032/MC-Vector'

  livecheck do
    url 'https://github.com/tukuyomil032/MC-Vector.git'
    strategy :git do |tags|
      tags.filter_map { |tag| tag[/^native-v(\d+\.\d+\.\d+)$/, 1] }
    end
  end

  depends_on macos: ">= :sequoia"
  auto_updates true
  app 'MC-Vector Native.app'

  caveats <<~EOS
    MC-Vector Native is ad-hoc signed and not notarized by Apple.
    If macOS Gatekeeper blocks the app on first launch:
      right-click MC-Vector Native.app → Open → Open anyway.
    The Native and Tauri editions share application data. Uninstalling this Cask keeps that data.
  EOS
end
