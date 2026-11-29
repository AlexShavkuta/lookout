import Foundation

/// Audio facts the voice gate needs.
public struct AudioState: Sendable, Equatable {
    /// Output goes to headphones (wired jack, Bluetooth, AirPods).
    public var outputIsHeadphones: Bool
    /// Output device name, for the menu.
    public var outputName: String
    /// 0...1, nil if the device has no readable volume.
    public var volume: Float?
    public var muted: Bool
    /// Some process is using the default microphone: treated as "in a call".
    public var micInUse: Bool

    public init(outputIsHeadphones: Bool = false, outputName: String = "", volume: Float? = nil,
                muted: Bool = false, micInUse: Bool = false) {
        self.outputIsHeadphones = outputIsHeadphones
        self.outputName = outputName
        self.volume = volume
        self.muted = muted
        self.micInUse = micInUse
    }

    /// Whether speaking out loud is acceptable right now.
    public func canSpeak(onSpeakers: Bool) -> Bool {
        if muted || micInUse { return false }
        if let volume, volume < 0.05 { return false }
        return outputIsHeadphones || onSpeakers
    }
}

/// A snapshot of the user's situation, taken when a decision is made.
public struct UserContext: Sendable {
    public var frontmostPID: Int32?
    public var frontmostBundleID: String?
    /// Seconds since the last keyboard or mouse input.
    public var idleSeconds: Double
    public var audio: AudioState
    public var paused: Bool
    /// Screen locked or the login window is in front: nobody can see or should hear alerts.
    public var screenLocked: Bool

    public init(frontmostPID: Int32? = nil, frontmostBundleID: String? = nil, idleSeconds: Double = 0,
                audio: AudioState = AudioState(), paused: Bool = false, screenLocked: Bool = false) {
        self.frontmostPID = frontmostPID
        self.frontmostBundleID = frontmostBundleID
        self.idleSeconds = idleSeconds
        self.audio = audio
        self.paused = paused
        self.screenLocked = screenLocked
    }

    public var inCall: Bool { audio.micInUse }

    /// Hold alerts: in a call, or the screen is locked.
    public var unavailable: Bool { inCall || screenLocked }

    /// The user is actively using the app that hosts this agent, so they can already see it.
    /// Without Screen Recording permission we only know the app, not the window.
    public func isLooking(at host: HostApp?) -> Bool {
        guard let host, idleSeconds < 30 else { return false }
        if let pid = host.pid, pid == frontmostPID { return true }
        if let bundle = host.bundleID, bundle == frontmostBundleID { return true }
        return false
    }
}
