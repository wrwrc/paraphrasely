import Carbon.HIToolbox

public enum HotkeyError: Error, Sendable, Hashable {
    /// The hotkey is not valid (see ``Hotkey/isValid``).
    case invalid
    /// Another application, or the system, already owns this combination.
    case alreadyTaken
    /// Carbon refused the registration with this status.
    case registrationFailed(OSStatus)
}

/// What the Carbon callback needs. The callback cannot capture, so it gets a pointer to this.
/// Only touched on the main thread.
private final class HotkeyBox: @unchecked Sendable {
    var activeID: UInt32 = 0
    var handler: (@MainActor () -> Void)?
}

private let hotkeySignature: OSType = 0x5052_5048  // 'PRPH'

private func hotkeyEventCallback(
    _ next: EventHandlerCallRef?,
    _ event: EventRef?,
    _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(
        event,
        EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID),
        nil,
        MemoryLayout<EventHotKeyID>.size,
        nil,
        &hotKeyID
    )
    guard status == noErr, hotKeyID.signature == hotkeySignature else {
        return OSStatus(eventNotHandledErr)
    }
    let box = Unmanaged<HotkeyBox>.fromOpaque(userData).takeUnretainedValue()
    guard hotKeyID.id == box.activeID else { return OSStatus(eventNotHandledErr) }
    MainActor.assumeIsolated {
        box.handler?()
    }
    return noErr
}

/// Registers one system-wide hotkey through Carbon's `RegisterEventHotKey`.
///
/// Registration needs no Accessibility permission and works while other apps are in front. The
/// handler only fires while the application's event loop runs (an `NSApplication`).
@MainActor
public final class HotkeyCenter {
    private static var nextID: UInt32 = 1

    /// The hotkey currently registered by this center, if any.
    public private(set) var hotkey: Hotkey?

    private let box = HotkeyBox()
    // Carbon refs are plain pointers; they are only touched on the main actor and in deinit.
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    public init() {}

    isolated deinit {
        teardown()
    }

    /// Registers the hotkey, replacing any hotkey this center registered before. On failure the
    /// previous hotkey stays registered. `handler` is called on the main actor on each press.
    ///
    /// Needs no Accessibility permission and works while other apps are in front. The
    /// application's event loop (`NSApplication`) must be running for the handler to fire.
    public func register(
        _ hotkey: Hotkey,
        handler: @escaping @MainActor () -> Void
    ) throws(HotkeyError) {
        guard hotkey.isValid else { throw .invalid }

        if hotkey == self.hotkey, hotKeyRef != nil {
            box.handler = handler
            return
        }

        try installHandlerIfNeeded()

        let id = Self.nextID
        Self.nextID &+= 1
        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            hotkey.keyCode,
            hotkey.carbonModifiers,
            EventHotKeyID(signature: hotkeySignature, id: id),
            GetApplicationEventTarget(),
            0,
            &newRef
        )
        guard status == noErr, let newRef else {
            if hotKeyRef == nil { removeHandler() }
            throw status == OSStatus(eventHotKeyExistsErr)
                ? .alreadyTaken : .registrationFailed(status)
        }

        if let old = hotKeyRef { UnregisterEventHotKey(old) }
        hotKeyRef = newRef
        box.activeID = id
        box.handler = handler
        self.hotkey = hotkey
    }

    /// Removes the registered hotkey, if any.
    public func unregister() {
        teardown()
        hotkey = nil
    }

    private func installHandlerIfNeeded() throws(HotkeyError) {
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var ref: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            hotkeyEventCallback,
            1,
            &spec,
            Unmanaged.passUnretained(box).toOpaque(),
            &ref
        )
        guard status == noErr, let ref else { throw .registrationFailed(status) }
        handlerRef = ref
    }

    private func removeHandler() {
        if let ref = handlerRef { RemoveEventHandler(ref) }
        handlerRef = nil
    }

    private func teardown() {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        hotKeyRef = nil
        removeHandler()
        box.handler = nil
        box.activeID = 0
    }
}
