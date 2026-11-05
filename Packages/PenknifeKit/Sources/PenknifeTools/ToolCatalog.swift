import PenknifeCore
import LinkCleaner
import TextTools
import PasswordGenerator
import QRStudio
import PhotoPrivacy
import ImageTools
import ColorTools
import PDFTools
import NetworkTools
import VideoCompressor

/// The complete list of tools shipped in Penknife.
///
/// The app and the Share Extension build their ``ToolRegistry`` from this
/// list, so a tool becomes available everywhere by being added here.
public enum ToolCatalog {
    /// Every tool engine, in registration order within each category.
    public static let engines: [any ToolEngine] = [
        LinkCleanerEngine(),
        TextToolsEngine(),
        PasswordGeneratorEngine(),
        QRStudioEngine(),
        PhotoPrivacyEngine(),
        ImageToolsEngine(),
        ColorPickerEngine(),
        PDFToolsEngine(),
        NetworkToolsEngine(),
        VideoCompressorEngine(),
    ]
}
