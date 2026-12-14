extension SelectionService {
    /// A service wired to the real system: Accessibility, the general pasteboard, synthetic key
    /// events and running applications.
    ///
    /// Call it on the main actor. It needs the Accessibility permission to do anything useful;
    /// without it `capture()` and `replace(_:with:)` throw `notTrusted`.
    public static func live(
        configuration: SelectionConfiguration = SelectionConfiguration()
    ) -> SelectionService {
        SelectionService(
            accessibility: SystemAccessibility(),
            pasteboard: SystemPasteboard(),
            keys: SystemKeyPoster(),
            apps: SystemApplications(),
            configuration: configuration
        )
    }
}
