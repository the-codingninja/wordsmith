// Sources/Wordsmith/Accessibility/AccessibilityBridge.swift
import AppKit
import ApplicationServices

enum AccessibilityError: Error, LocalizedError {
    case noFocusedApp
    case noFocusedElement
    case attributeNotSupported(String)
    case readFailed(String)
    case writeFailed(String)
    case notTrusted

    var errorDescription: String? {
        switch self {
        case .noFocusedApp: return "No focused application found"
        case .noFocusedElement: return "No focused UI element found"
        case .attributeNotSupported(let attr): return "Attribute not supported: \(attr)"
        case .readFailed(let msg): return "Read failed: \(msg)"
        case .writeFailed(let msg): return "Write failed: \(msg)"
        case .notTrusted: return "Accessibility permission not granted"
        }
    }
}

final class AccessibilityBridge {

    /// Get the AXUIElement for the currently focused application
    func getFocusedApp() throws -> AXUIElement {
        guard AXIsProcessTrusted() else {
            throw AccessibilityError.notTrusted
        }

        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            throw AccessibilityError.noFocusedApp
        }

        return AXUIElementCreateApplication(frontApp.processIdentifier)
    }

    /// Get the focused UI element within the focused application
    func getFocusedElement() throws -> AXUIElement {
        let app = try getFocusedApp()

        var focusedElement: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focusedElement)

        guard result == .success, let element = focusedElement else {
            throw AccessibilityError.noFocusedElement
        }

        return (element as! AXUIElement)
    }

    /// Read a string attribute from an AXUIElement
    func readAttribute(_ attribute: String, from element: AXUIElement) throws -> String {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)

        guard result == .success, let stringValue = value as? String else {
            throw AccessibilityError.readFailed("Could not read \(attribute), error: \(result.rawValue)")
        }

        return stringValue
    }

    /// Write a string attribute to an AXUIElement
    func writeAttribute(_ attribute: String, value: String, to element: AXUIElement) throws {
        let result = AXUIElementSetAttributeValue(element, attribute as CFString, value as CFTypeRef)

        guard result == .success else {
            throw AccessibilityError.writeFailed("Could not write \(attribute), error: \(result.rawValue)")
        }
    }

    /// Check if an element supports a specific attribute
    func supportsAttribute(_ attribute: String, element: AXUIElement) -> Bool {
        var names: CFArray?
        let result = AXUIElementCopyAttributeNames(element, &names)
        guard result == .success, let attributeNames = names as? [String] else {
            return false
        }
        return attributeNames.contains(attribute)
    }

    /// Get the bundle identifier of the focused app
    func getFocusedAppBundleId() -> String? {
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    /// Get the PID of the focused app
    func getFocusedAppPID() -> pid_t? {
        return NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    // MARK: - AX Helper Methods for Monitoring

    /// Read the role attribute from an AXUIElement
    func getElementRole(_ element: AXUIElement) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
        guard result == .success, let role = value as? String else { return nil }
        return role
    }

    /// Read the position attribute from an AXUIElement
    func getElementPosition(_ element: AXUIElement) -> NSPoint? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &value)
        guard result == .success, let axValue = value else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(axValue as! AXValue, .cgPoint, &point) else { return nil }
        return NSPoint(x: point.x, y: point.y)
    }

    /// Read the size attribute from an AXUIElement
    func getElementSize(_ element: AXUIElement) -> NSSize? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value)
        guard result == .success, let axValue = value else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(axValue as! AXValue, .cgSize, &size) else { return nil }
        return NSSize(width: size.width, height: size.height)
    }

    /// Get the frame (position + size) of an AXUIElement
    func getElementFrame(_ element: AXUIElement) -> NSRect? {
        guard let position = getElementPosition(element),
              let size = getElementSize(element) else { return nil }
        return NSRect(origin: position, size: size)
    }

    /// Read the value attribute from an AXUIElement (full text content)
    func readValue(from element: AXUIElement) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
        guard result == .success, let stringValue = value as? String else { return nil }
        return stringValue
    }

    /// Get the parent element of an AXUIElement
    func getParent(_ element: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &value)
        guard result == .success, let parent = value else { return nil }
        return (parent as! AXUIElement)
    }

    /// Get the children of an AXUIElement
    func getChildren(_ element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
        guard result == .success, let children = value as? [AXUIElement] else { return nil }
        return children
    }

    /// Check if an element is a text input element (text field, text area, web area, or group with a value)
    func isTextInputElement(_ element: AXUIElement) -> Bool {
        guard let role = getElementRole(element) else { return false }
        let textRoles: Set<String> = [
            kAXTextFieldRole as String,
            kAXTextAreaRole as String,
            "AXWebArea",
        ]
        if textRoles.contains(role) {
            return true
        }
        // Check if it's a group with AXValue (e.g., some contenteditable elements)
        if role == (kAXGroupRole as String) {
            return readValue(from: element) != nil
        }
        return false
    }

    /// Read the description of an AXUIElement
    func getElementDescription(_ element: AXUIElement) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXDescriptionAttribute as CFString, &value)
        guard result == .success, let desc = value as? String else { return nil }
        return desc
    }
}
