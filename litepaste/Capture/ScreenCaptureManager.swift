//
//  ScreenCaptureManager.swift
//  litepaste
//

import AppKit
import ScreenCaptureKit

/// Captures screen content using ScreenCaptureKit
@MainActor
final class ScreenCaptureManager {
    
    static let shared = ScreenCaptureManager()
    
    private init() {}
    
    // MARK: - Capture
    
    /// Capture all displays and return a composite image
    func captureAllDisplays() async -> NSImage? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let display = content.displays.first else { return nil }
            
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = display.width
            config.height = display.height
            config.pixelFormat = kCVPixelFormatType_32BGRA
            
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return nsImage(from: image)
        } catch {
            print("[ScreenCaptureManager] capture error: \(error)")
            return nil
        }
    }
    
    /// Capture a specific rect from all displays
    func captureRect(_ rect: CGRect) async -> NSImage? {
        guard let fullImage = await captureAllDisplays() else { return nil }
        return cropImage(fullImage, to: rect)
    }
    
    // MARK: - Permission Check
    
    func checkPermission() async -> Bool {
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            return true
        } catch {
            return false
        }
    }
    
    func requestPermission() async -> Bool {
        // ScreenCaptureKit doesn't have a direct permission request API
        // The system will prompt when first used
        return await checkPermission()
    }
    
    // MARK: - Helpers
    
    private func nsImage(from cgImage: CGImage) -> NSImage {
        NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
    
    private func cropImage(_ image: NSImage, to rect: CGRect) -> NSImage? {
        // Convert from flipped coordinate system
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        
        let fullHeight = CGFloat(cgImage.height)
        let flippedRect = CGRect(
            x: rect.origin.x,
            y: fullHeight - rect.origin.y - rect.height,
            width: rect.width,
            height: rect.height
        )
        
        guard let cropped = cgImage.cropping(to: flippedRect) else { return nil }
        return NSImage(cgImage: cropped, size: rect.size)
    }
}
