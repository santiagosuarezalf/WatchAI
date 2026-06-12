//
//  CameraPicker.swift
//  WatchAI
//
//  Envoltorio SwiftUI de la cámara del sistema (UIImagePickerController).
//  Solo funciona en un iPhone real; en el simulador HomeView usa la galería.
//

import SwiftUI
import UIKit

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(_ parent: CameraPicker) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImage(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// Achica fotos a máx. 3072 px (~360 DPI en hoja carta, calidad de escáner)
// usando ImageIO, la API de Apple para esto: maneja HEIC, HDR y orientación
// sin sorpresas (dibujar en un lienzo a mano producía imágenes negras con HDR).
enum ImageDownsampler {

    static func jpeg(from data: Data, maxDimension: CGFloat = 3072,
                     quality: CGFloat = 0.8) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,   // respeta la orientación
            kCGImageSourceThumbnailMaxPixelSize: maxDimension,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: quality)
    }

    static func jpeg(from image: UIImage, maxDimension: CGFloat = 3072,
                     quality: CGFloat = 0.8) -> Data? {
        guard let raw = image.jpegData(compressionQuality: 0.9) else { return nil }
        return jpeg(from: raw, maxDimension: maxDimension, quality: quality)
    }
}
