import AppKit
import RedlampDesign
import RedlampEngineAPI
import SwiftUI

/// Detail, Lens Corrections, Transform, Effects, Border and Calibration. Their sliders come from the
/// parameter schema, so any the engine doesn't render yet show dimmed with their phase.
@MainActor
@_spi(Harness) public enum ReferencePanelViews {
    public static func detail(model: EditorModel) -> PanelSectionView {
        let rows = PanelRows(model: model)
        let sharpening: [ParameterID] = [.sharpenAmount, .sharpenRadius, .sharpenDetail, .sharpenMasking]
        let luminance: [ParameterID] = [.noiseLuminance, .noiseLuminanceDetail, .noiseLuminanceContrast]
        return rows.panel(
            .detail,
            rows: [rows.header("Sharpening", sharpening)]
                + rows.sliders(sharpening)
                + [rows.header("Noise Reduction", luminance)]
                + rows.sliders(luminance)
                + [rows.gap()]
                + rows.sliders([.noiseColor, .noiseColorDetail, .noiseColorSmoothness]),
        )
    }

    public static func lens(model: EditorModel) -> PanelSectionView {
        let rows = PanelRows(model: model)
        let manual: [ParameterID] = [.lensDistortion, .lensVignetting, .lensVignettingMidpoint]
        let profile: [ParameterID] = [.lensProfileDistortion, .lensProfileVignetting]
        // In the panel's own stack SwiftUI leaves a point above the first checkbox (their
        // alignment insets) that a separately hosted one doesn't; the harness's Lens parity
        // scene checks it.
        return rows.panel(
            .lens,
            rows: [
                rows.native(ParameterToggle(
                    parameter: .lensRemoveChromaticAberration,
                    help: "Realign red and blue fringes at edges, from the lens profile or measured from the photo",
                ).padding(.top, 1)),
                rows.native(ProfileCorrectionsToggle()),
                rows.header("Profile", profile),
                rows.controls("Setup", LensProfileSetupPicker()),
                rows.controls("Make", LensProfilePicker(level: .make)),
                rows.controls("Model", LensProfilePicker(level: .model)),
                rows.controls("Profile", LensProfilePicker(level: .profile)),
            ] + rows.sliders(profile) + [rows.header("Defringe", LensPanel.defringe)] + rows.sliders(LensPanel.defringe)
                + [rows.header("Manual", manual)] + rows.sliders(manual),
        )
    }

    public static func transform(model: EditorModel) -> PanelSectionView {
        let rows = PanelRows(model: model)
        return rows.panel(.transform, rows: [
            rows.controls("Upright", UprightButtons()),
            rows.header("Manual", PanelID.transform.parameters),
        ] + rows.sliders(PanelID.transform.parameters))
    }

    public static func effects(model: EditorModel) -> PanelSectionView {
        let rows = PanelRows(model: model)
        let vignette: [ParameterID] = [
            .vignetteAmount, .vignetteMidpoint, .vignetteRoundness, .vignetteFeather, .vignetteHighlights,
        ]
        let grain: [ParameterID] = [.grainAmount, .grainSize, .grainRoughness, .grainColor]
        let halation: [ParameterID] = [.halationAmount, .halationSize]
        let bloom: [ParameterID] = [.bloomAmount, .bloomSize]
        let leak: [ParameterID] = [.leakAmount, .leakWarmth, .leakVariation]
        let dust: [ParameterID] = [.dustAmount, .scratchAmount]
        var contents = [
            rows.header("Post-Crop Vignetting", vignette),
            rows.controls("Style", VignetteStylePicker()),
        ]
        contents += rows.sliders(vignette)
        for (title, parameters) in [
            ("Grain", grain), ("Halation", halation), ("Bloom", bloom),
            ("Light Leak", leak), ("Dust & Scratches", dust),
        ] {
            contents.append(rows.header(title, parameters))
            contents += rows.sliders(parameters)
        }
        contents.append(rows.native(FrameOverPhotoSection()))
        contents.append(rows.header("Camera Recipe", PanelID.cameraRecipeParameters))
        contents.append(rows.native(FirmwareModelControls()))
        contents += rows.sliders(PanelID.cameraRecipeParameters)
        return rows.panel(.effects, rows: contents)
    }

    public static func border(model: EditorModel) -> PanelSectionView {
        let rows = PanelRows(model: model)
        return rows.panel(.border, rows: [
            rows.controls("Style", BorderStylePicker()),
            rows.native(BorderOptions()),
        ])
    }

    public static func calibration(model: EditorModel) -> PanelSectionView {
        let rows = PanelRows(model: model)
        let primaries: [(String, [ParameterID])] = [
            ("Red Primary", [.calibrationRedHue, .calibrationRedSaturation]),
            ("Green Primary", [.calibrationGreenHue, .calibrationGreenSaturation]),
            ("Blue Primary", [.calibrationBlueHue, .calibrationBlueSaturation]),
        ]
        return rows.panel(.calibration, rows: [
            rows.controls("Process", ProcessVersion()),
            rows.header("Shadows", [.calibrationShadowsTint]),
            rows.slider(.calibrationShadowsTint),
        ] + primaries.flatMap { title, parameters in [rows.header(title, parameters)] + rows.sliders(parameters) })
    }
}
