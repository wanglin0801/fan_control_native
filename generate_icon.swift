#!/usr/bin/env swift
//
//  generate_icon.swift
//  生成现代简洁的 FanControl 应用图标
//
//  设计：圆角方形 + 蓝色渐变背景 + 白色风扇叶片
//

import Cocoa
import CoreGraphics
import CoreText

let outputDir = "/Users/w/projects/fan/fan_control_native/Resources/Assets.xcassets/AppIcon.appiconset"

// MARK: - 绘制图标

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    let rect = CGRect(x: 0, y: 0, width: size, height: size)

    // 1. 圆角方形背景（macOS Big Sur 风格，圆角约为边长的 22.5%）
    let cornerRadius = size * 0.225
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
    bgPath.addClip()

    // 2. 蓝色渐变背景
    let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            CGColor(red: 0.0, green: 0.48, blue: 1.0, alpha: 1.0),    // #007AFF
            CGColor(red: 0.0, green: 0.35, blue: 0.80, alpha: 1.0),   // #0059CC
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 0, y: size),
        end: CGPoint(x: size, y: 0),
        options: []
    )

    // 3. 添加微妙的内发光（顶部高光）
    let highlightRect = CGRect(x: 0, y: size * 0.5, width: size, height: size * 0.5)
    let highlightPath = NSBezierPath(roundedRect: highlightRect, xRadius: cornerRadius, yRadius: cornerRadius)
    let highlightGradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.0),
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.08),
        ] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.saveGState()
    highlightPath.addClip()
    ctx.drawLinearGradient(
        highlightGradient,
        start: CGPoint(x: size * 0.5, y: size * 0.5),
        end: CGPoint(x: size * 0.5, y: size),
        options: []
    )
    ctx.restoreGState()

    // 4. 绘制风扇叶片（3 叶片，旋转对称）
    let cx = size * 0.5
    let cy = size * 0.5
    let bladeLength = size * 0.28
    let bladeWidth = size * 0.14

    ctx.saveGState()
    ctx.translateBy(x: cx, y: cy)

    for i in 0..<3 {
        ctx.saveGState()
        let angle = CGFloat(i) * (2.0 * .pi / 3.0)
        ctx.rotate(by: angle)

        // 叶片形状：水滴形/弯刀形
        let bladePath = NSBezierPath()
        let w = bladeWidth / 2
        let l = bladeLength

        // 从中心向外延伸的弯刀形叶片
        bladePath.move(to: NSPoint(x: 0, y: w * 0.3))
        bladePath.curve(
            to: NSPoint(x: l, y: 0),
            controlPoint1: NSPoint(x: l * 0.3, y: w),
            controlPoint2: NSPoint(x: l * 0.7, y: w * 0.8)
        )
        bladePath.curve(
            to: NSPoint(x: 0, y: -w * 0.3),
            controlPoint1: NSPoint(x: l * 0.7, y: -w * 0.8),
            controlPoint2: NSPoint(x: l * 0.3, y: -w)
        )
        bladePath.close()

        // 白色填充 + 微妙阴影
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: CGColor(gray: 0, alpha: 0.15))
        NSColor.white.setFill()
        bladePath.fill()
        ctx.restoreGState()

        ctx.restoreGState()
    }

    // 5. 中心圆点（风扇轴心）
    let hubRadius = size * 0.05
    let hubRect = CGRect(x: -hubRadius, y: -hubRadius, width: hubRadius * 2, height: hubRadius * 2)
    let hubPath = NSBezierPath(ovalIn: hubRect)

    // 轴心：白色 + 内圈蓝色
    NSColor.white.setFill()
    hubPath.fill()

    let innerHubRadius = hubRadius * 0.5
    let innerHubRect = CGRect(x: -innerHubRadius, y: -innerHubRadius, width: innerHubRadius * 2, height: innerHubRadius * 2)
    let innerHubPath = NSBezierPath(ovalIn: innerHubRect)
    NSColor(red: 0.0, green: 0.35, blue: 0.80, alpha: 1.0).setFill()
    innerHubPath.fill()

    ctx.restoreGState()

    image.unlockFocus()
    return image
}

// MARK: - 保存各尺寸

func savePNG(_ image: NSImage, size: CGFloat, filename: String) {
    let scaledImage = NSImage(size: NSSize(width: size, height: size))
    scaledImage.lockFocus()
    image.draw(
        in: NSRect(x: 0, y: 0, width: size, height: size),
        from: .zero,
        operation: .copy,
        fraction: 1.0
    )
    scaledImage.unlockFocus()

    guard let tiffData = scaledImage.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiffData),
          let pngData = rep.representation(using: .png, properties: [:]) else {
        print("Failed to create PNG for \(filename)")
        return
    }

    let path = "\(outputDir)/\(filename)"
    do {
        try pngData.write(to: URL(fileURLWithPath: path))
        print("✓ \(filename) (\(Int(size))x\(Int(size)))")
    } catch {
        print("✗ Failed to write \(filename): \(error)")
    }
}

// MARK: - Main

print("Generating FanControl app icon...")

// 先生成 1024x1024 高分辨率主图
let masterIcon = drawIcon(size: 1024)

// 输出所有尺寸
savePNG(masterIcon, size: 16,   filename: "icon_16x16.png")
savePNG(masterIcon, size: 32,   filename: "icon_32x32.png")
savePNG(masterIcon, size: 64,   filename: "icon_64x64.png")
savePNG(masterIcon, size: 128,  filename: "icon_128x128.png")
savePNG(masterIcon, size: 256,  filename: "icon_256x256.png")
savePNG(masterIcon, size: 512,  filename: "icon_512x512.png")
savePNG(masterIcon, size: 1024, filename: "icon_1024x1024.png")

print("\nDone! All icon sizes generated.")
