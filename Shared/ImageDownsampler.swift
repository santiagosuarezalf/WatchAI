//
//  ImageDownsampler.swift
//  WatchAI
//
//  Reducción de fotos, compartida por el iPhone y el Watch (antes vivía solo
//  en el target de iOS y el reloj tenía su propia versión a mano, con otro
//  umbral). Usa ImageIO, la API de Apple para esto: maneja HEIC, HDR y
//  orientación sin sorpresas (dibujar en un lienzo a mano producía imágenes
//  negras con HDR).
//

import Foundation
import ImageIO
import UIKit

enum ImageDownsampler {

    /// Máximo para una foto que se va a mandar a la IA: ~360 DPI en hoja
    /// carta, calidad de escáner.
    static let fullMaxDimension: CGFloat = 3072

    /// Máximo para la copia que viaja al otro dispositivo en la sincronización.
    static let thumbnailMaxDimension: CGFloat = 384

    static func jpeg(from data: Data, maxDimension: CGFloat = fullMaxDimension,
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

    static func jpeg(from image: UIImage, maxDimension: CGFloat = fullMaxDimension,
                     quality: CGFloat = 0.8) -> Data? {
        guard let raw = image.jpegData(compressionQuality: 0.9) else { return nil }
        return jpeg(from: raw, maxDimension: maxDimension, quality: quality)
    }

    /// Copia liviana para la sincronización. Si achicar no ayuda (una foto ya
    /// diminuta), devuelve el original en vez de una versión peor.
    static func thumbnail(_ data: Data, maxDimension: CGFloat = thumbnailMaxDimension,
                          quality: CGFloat = 0.45) -> Data {
        guard let reduced = jpeg(from: data, maxDimension: maxDimension, quality: quality) else {
            return data
        }
        return reduced.count < data.count ? reduced : data
    }
}
