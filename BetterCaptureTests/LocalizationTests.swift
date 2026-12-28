//
//  LocalizationTests.swift
//  BetterCaptureTests
//

import Foundation
import Testing
@testable import BetterCapture

@MainActor
struct LocalizationTests {
    private nonisolated static let translations = ["de", "es", "fr", "pl", "pt-BR", "zh-Hans"]

    private let app = Bundle(for: NotificationService.self)

    private func bundle(for language: String) throws -> Bundle {
        let url = try #require(app.url(forResource: language, withExtension: "lproj"))
        return try #require(Bundle(url: url))
    }

    @Test(arguments: translations)
    func permissionDescriptionsAreInAppBundle(language: String) throws {
        #expect(app.developmentLocalization == "en")
        #expect(app.localizations.contains(language))
        let localized = try bundle(for: language)
        for key in ["NSMicrophoneUsageDescription", "NSCameraUsageDescription", "NSScreenCaptureUsageDescription"] {
            let source = try #require(app.infoDictionary?[key] as? String)
            let translated = localized.localizedString(forKey: key, value: nil, table: "InfoPlist")
            #expect(translated != key)
            #expect(translated != source)
            #expect(translated.contains("BetterCapture"))
        }
    }

    @Test func frameRateFormatsInBothLanguages() throws {
        let english = try bundle(for: "en")
        let chinese = try bundle(for: "zh-Hans")
        let rates: [(FrameRate, String, String)] = [
            (.native, "Native", "原生"), (.fps24, "24 fps", "24 帧/秒"),
            (.fps30, "30 fps", "30 帧/秒"), (.fps60, "60 fps", "60 帧/秒")
        ]
        for (rate, source, translated) in rates {
            #expect(rate.displayName(bundle: english) == source)
            #expect(rate.displayName(bundle: chinese) == translated)
        }
    }

    @Test func notificationFormatPreservesFilenameAndLineBreak() throws {
        let chinese = try bundle(for: "zh-Hans")
        let filename = "Demo 50%.mov"
        let reason = "录制意外停止"
        let body = String(localized: "What was recorded so far was saved to \(filename)\n\(reason)", bundle: chinese)
        #expect(body == "已将部分录制保存至 Demo 50%.mov\n录制意外停止")
    }

    @Test(arguments: translations)
    func localizesAppErrorsOnlyForPresentation(language: String) throws {
        let english = try bundle(for: "en")
        let localized = try bundle(for: language)
        let errors: [Error] = [
            CaptureError.noContentFilterSelected, CaptureError.failedToCreateStream, CaptureError.captureAlreadyRunning,
            CaptureError.screenRecordingPermissionDenied, CaptureError.microphonePermissionDenied,
            CaptureError.cameraPermissionDenied, CaptureError.selectedDisplayDisconnected,
            AssetWriterError.failedToCreateWriter, AssetWriterError.writerNotReady, AssetWriterError.noOutputURL,
            AssetWriterError.noFramesWritten, AssetWriterError.failedToStartWriting(nil), AssetWriterError.writingFailed(nil)
        ]
        for error in errors {
            #expect(error.recordingNotificationDescription(bundle: english) == error.localizedDescription)
            #expect(error.recordingNotificationDescription(bundle: localized) != error.localizedDescription)
        }
    }

    @Test func writerErrorKeepsUnderlyingReason() throws {
        let chinese = try bundle(for: "zh-Hans")
        let underlying = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Disk 50% full"])
        let writer = AssetWriterError.writingFailed(underlying)
        #expect(writer.recordingNotificationDescription(bundle: chinese) == "写入失败：Disk 50% full")
        #expect(writer.errorDescription == "Writing failed: Disk 50% full")
    }
}
