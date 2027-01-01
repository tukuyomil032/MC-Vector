cask 'mc-vector-native' do
  version "1.0.0"
  sha256 "b37a83f0db375fbfe41b9a89c2f1c9e01cffb6a65a582e91249c5ad5e2974c0a"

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
    macOS blocks the app the first time you open it. To allow it:
      open System Settings > Privacy & Security, scroll down, and click Open Anyway.
    The Native and Tauri editions share application data. Uninstalling this Cask keeps that data.
  EOS
end
