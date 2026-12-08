//
//  PresenterOverlayShape.swift
//  BetterCapture
//

import Foundation

/// The shape of BetterCapture's camera overlay
enum PresenterOverlayShape: String, CaseIterable, Identifiable {
    case circle
    case roundedSquare

    var id: String { rawValue }

    var label: String {
        switch self {
        case .circle: "Circle"
        case .roundedSquare: "Rounded Square"
        }
    }
}
