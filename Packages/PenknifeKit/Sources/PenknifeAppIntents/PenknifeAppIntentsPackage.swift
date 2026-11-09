import AppIntents

/// Penknife's App Intents, in one package the app lists. They live in this
/// module, which only the app links, so the share extension's bundle
/// exports no intents metadata and every action appears once in Shortcuts.
public struct PenknifeAppIntentsPackage: AppIntentsPackage {}
