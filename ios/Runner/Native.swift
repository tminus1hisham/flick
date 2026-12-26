import AVFoundation
import Flutter
import MediaPlayer
import Network
import UIKit

/// The iOS side of the channels in lib/ that Android answers in Kotlin. Torrents, picture-in-picture and Moviepire are
/// not here: Dart treats a missing channel as "not available".
final class Native {
  private let audio: AudioFocus
  private let media: NowPlaying
  private let brightness: Brightness
  private let device: DeviceChannel
  private let backup: BackupFiles

  init(_ messenger: FlutterBinaryMessenger) {
    audio = AudioFocus(messenger)
    media = NowPlaying(messenger)
    brightness = Brightness(messenger)
    device = DeviceChannel(messenger)
    backup = BackupFiles(messenger)
    IncomingLinks.shared.start(messenger)
  }
}

/// `flick/audio`: the sound, calls and unplugged headphones. Only relays; lib/audio_focus.dart decides.
private final class AudioFocus {
  private let channel: FlutterMethodChannel
  private var session: AVAudioSession { AVAudioSession.sharedInstance() }

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "flick/audio", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "request": result(self?.request() ?? false)
      case "abandon":
        // Fails while the player is still letting go of the sound, which is harmless: other apps wait a little longer.
        try? self?.session.setActive(false, options: .notifyOthersOnDeactivation)
        result(true)
      default: result(FlutterMethodNotImplemented)
      }
    }
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
    center.addObserver(self, selector: #selector(rerouted), name: AVAudioSession.routeChangeNotification, object: nil)
  }

  private func request() -> Bool {
    do {
      try session.setCategory(.playback, mode: .moviePlayback)
      try session.setActive(true)
      return true
    } catch {
      return false
    }
  }

  @objc private func interrupted(_ note: Notification) {
    guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      let type = AVAudioSession.InterruptionType(rawValue: raw)
    else { return }
    let options = AVAudioSession.InterruptionOptions(
      rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
    switch type {
    case .began: send("lostTransient")
    case .ended:
      DispatchQueue.main.async { [weak self] in
        guard let self = self else { return }
        self.send(options.contains(.shouldResume) && self.request() ? "gained" : "lost")
      }
    @unknown default: break
    }
  }

  @objc private func rerouted(_ note: Notification) {
    guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
      AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable
    else { return }
    send("noisy")
  }

  /// Route changes arrive on a background thread; channels need the main one.
  private func send(_ event: String) {
    DispatchQueue.main.async { [weak self] in self?.channel.invokeMethod("event", arguments: event) }
  }
}

/// `flick/media`: the lock screen, Control Centre and headset buttons. Contract in lib/media_controls.dart.
private final class NowPlaying {
  private let channel: FlutterMethodChannel
  private var info: [String: Any] = [:]
  private var artworkURL: String?
  private var artwork: MPMediaItemArtwork?
  private var listening = false

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "flick/media", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "update":
        self?.update(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "clear":
        self?.clear()
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func update(_ args: [String: Any]) {
    listen()
    let duration = (args["durationMs"] as? NSNumber)?.doubleValue ?? 0
    let playing = args["playing"] as? Bool ?? false
    info = [
      MPMediaItemPropertyTitle: args["title"] as? String ?? "",
      MPNowPlayingInfoPropertyElapsedPlaybackTime: ((args["positionMs"] as? NSNumber)?.doubleValue ?? 0) / 1000,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? (args["rate"] as? NSNumber)?.doubleValue ?? 1 : 0,
    ]
    if let subtitle = args["subtitle"] as? String { info[MPMediaItemPropertyArtist] = subtitle }
    if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration / 1000 }
    let commands = MPRemoteCommandCenter.shared()
    commands.nextTrackCommand.isEnabled = args["canNext"] as? Bool ?? false
    commands.changePlaybackPositionCommand.isEnabled = duration > 0
    let url = args["artwork"] as? String
    if url != artworkURL {
      artworkURL = url
      artwork = nil
      load(url)
    }
    publish()
  }

  private func publish() {
    if let artwork = artwork { info[MPMediaItemPropertyArtwork] = artwork }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  private func load(_ address: String?) {
    guard let address = address, let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased())
    else { return }
    URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
      guard let data = data, let image = UIImage(data: data) else { return }
      DispatchQueue.main.async {
        // The episode may have changed, or the player closed, while the picture loaded.
        guard let self = self, self.artworkURL == address else { return }
        self.artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        self.publish()
      }
    }.resume()
  }

  private func listen() {
    if listening { return }
    listening = true
    let commands = MPRemoteCommandCenter.shared()
    commands.skipForwardCommand.preferredIntervals = [10]
    commands.skipBackwardCommand.preferredIntervals = [10]
    for (command, action) in [
      (commands.playCommand, "play"), (commands.pauseCommand, "pause"), (commands.togglePlayPauseCommand, "toggle"),
      (commands.nextTrackCommand, "next"), (commands.skipForwardCommand, "seekForward"),
      (commands.skipBackwardCommand, "seekBackward"),
    ] as [(MPRemoteCommand, String)] {
      command.addTarget { [weak self] _ in self?.send(action) ?? .commandFailed }
    }
    commands.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
      return self?.send("seekTo", Int(event.positionTime * 1000)) ?? .commandFailed
    }
  }

  private func send(_ action: String, _ positionMs: Int? = nil) -> MPRemoteCommandHandlerStatus {
    var args: [String: Any] = ["action": action]
    if let positionMs = positionMs { args["positionMs"] = positionMs }
    DispatchQueue.main.async { [weak self] in self?.channel.invokeMethod("command", arguments: args) }
    return .success
  }

  private func clear() {
    artworkURL = nil
    artwork = nil
    info = [:]
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    guard listening else { return }
    listening = false
    let commands = MPRemoteCommandCenter.shared()
    for command in [
      commands.playCommand, commands.pauseCommand, commands.togglePlayPauseCommand, commands.nextTrackCommand,
      commands.skipForwardCommand, commands.skipBackwardCommand, commands.changePlaybackPositionCommand,
    ] as [MPRemoteCommand] {
      command.removeTarget(nil)
    }
  }
}

/// `flick/brightness`: `get` answers 0 to 1, `set` takes it, and -1 puts the viewer's own level back. iOS changes the
/// whole phone's brightness, not one window's, so it is also put back whenever Flick leaves the screen.
private final class Brightness {
  private let channel: FlutterMethodChannel
  private var original: CGFloat?
  private var chosen: CGFloat?

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "flick/brightness", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "get": result(Double(UIScreen.main.brightness))
      case "set":
        self?.set(CGFloat((call.arguments as? NSNumber)?.doubleValue ?? -1))
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(leave), name: UIApplication.willResignActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(leave), name: UIApplication.willTerminateNotification, object: nil)
    center.addObserver(self, selector: #selector(back), name: UIApplication.didBecomeActiveNotification, object: nil)
  }

  private func set(_ level: CGFloat) {
    if level < 0 {
      if chosen != nil, let original = original { UIScreen.main.brightness = original }
      original = nil
      chosen = nil
      return
    }
    if original == nil { original = UIScreen.main.brightness }
    chosen = min(max(level, 0), 1)
    UIScreen.main.brightness = chosen!
  }

  @objc private func leave() {
    if chosen != nil, let original = original { UIScreen.main.brightness = original }
  }

  @objc private func back() {
    guard let chosen = chosen else { return }
    // The viewer may have changed it meanwhile: that is the level to put back later.
    original = UIScreen.main.brightness
    UIScreen.main.brightness = chosen
  }
}

/// The two `flick/torrent` methods that aren't about torrents: `metered` and `openExternal`.
private final class DeviceChannel {
  private let channel: FlutterMethodChannel
  private let monitor = NWPathMonitor()

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "flick/torrent", binaryMessenger: messenger)
    monitor.start(queue: .main)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "metered":
        guard let path = self?.monitor.currentPath else { return result(false) }
        result(path.isExpensive || path.isConstrained)
      case "openExternal":
        let address = (call.arguments as? [String: Any])?["url"] as? String ?? ""
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased()) else {
          return result(FlutterError(code: "external", message: "only http/https URLs are allowed", details: nil))
        }
        UIApplication.shared.open(url) { opened in
          result(opened ? nil : FlutterError(code: "noHandler", message: nil, details: nil))
        }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// `flick/incoming`: `stremio://` links. The link waits here until Dart takes it, once.
final class IncomingLinks {
  static let shared = IncomingLinks()
  private var channel: FlutterMethodChannel?
  private var link: String?

  fileprivate func start(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "flick/incoming", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [weak self] call, result in
      guard call.method == "take" else { return result(FlutterMethodNotImplemented) }
      result(self?.link.map { ["link": $0] })
      self?.link = nil
    }
  }

  func open(_ contexts: Set<UIOpenURLContext>) {
    guard let url = contexts.first?.url else { return }
    link = url.absoluteString
    channel?.invokeMethod("arrived", arguments: nil)
  }
}

/// `flick/backup`: the Files picker. Spec: design/backup.md.
private final class BackupFiles: NSObject, UIDocumentPickerDelegate {
  private static let limit = 16 * 1024 * 1024
  private let channel: FlutterMethodChannel
  private var reply: FlutterResult?
  /// The file being saved; nil while opening one.
  private var saving: URL?

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "flick/backup", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      guard self.reply == nil else { return result(FlutterError(code: "busy", message: nil, details: nil)) }
      switch call.method {
      case "save":
        let args = call.arguments as? [String: Any]
        let name = (args?["name"] as? String ?? "flick-backup.json").replacingOccurrences(of: "/", with: "-")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
          try Data((args?["text"] as? String ?? "").utf8).write(to: file, options: .atomic)
        } catch {
          return result(FlutterError(code: "failed", message: nil, details: nil))
        }
        self.saving = file
        self.show(UIDocumentPickerViewController(url: file, in: .exportToService), result)
      case "open":
        self.show(UIDocumentPickerViewController(documentTypes: ["public.json", "public.text", "public.data"], in: .import), result)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func show(_ picker: UIDocumentPickerViewController, _ result: @escaping FlutterResult) {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard var top = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else {
      finish()
      return result(FlutterError(code: "noHandler", message: nil, details: nil))
    }
    while let next = top.presentedViewController { top = next }
    reply = result
    picker.delegate = self
    top.present(picker, animated: true)
  }

  private func finish(_ answer: Any? = nil) {
    if let saving = saving { try? FileManager.default.removeItem(at: saving) }
    saving = nil
    let reply = self.reply
    self.reply = nil
    reply?(answer)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish() }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else { return finish() }
    if saving != nil { return finish(url.lastPathComponent) }
    do {
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
      if size > Self.limit { return finish(FlutterError(code: "tooLarge", message: nil, details: nil)) }
      finish(FlutterStandardTypedData(bytes: try Data(contentsOf: url)))
    } catch {
      finish(FlutterError(code: "failed", message: nil, details: nil))
    }
  }
}
