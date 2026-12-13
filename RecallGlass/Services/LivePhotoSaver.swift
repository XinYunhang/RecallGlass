import Foundation
import Photos
import AVFoundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum PhotoSaveError: LocalizedError {
    case permissionDenied
    case missingMedia
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "请在系统「设置 → 隐私与安全性 → 照片」中允许访问相册"
        case .missingMedia:
            return "未找到可保存的媒体文件"
        case .exportFailed(let reason):
            return "保存失败：\(reason)"
        }
    }
}

enum LivePhotoSaver {
    static func save(asset: MediaAsset) async throws -> String {
        let localImage = AppGroupConfig.resolveMediaURL(relativePath: asset.localImagePath)
        let localVideo = AppGroupConfig.resolveMediaURL(relativePath: asset.localVideoPath)

        switch asset.kind {
        case .livePhoto:
            let imageURL = try await resolveOrDownload(localURL: localImage, remoteString: asset.remoteImageURL, ext: "jpg")
            if let videoURL = try? await resolveOrDownload(localURL: localVideo, remoteString: asset.remoteVideoURL, ext: "mp4") {
                defer { cleanupTemp(videoURL, keepIfEquals: localVideo) }
                defer { cleanupTemp(imageURL, keepIfEquals: localImage) }
                try await saveAsNativeLivePhoto(stillImageURL: imageURL, motionVideoURL: videoURL)
                return "已保存实况照片到系统相册"
            } else {
                defer { cleanupTemp(imageURL, keepIfEquals: localImage) }
                try await saveStaticImage(url: imageURL)
                return "已保存图片到系统相册"
            }

        case .video:
            let videoURL = try await resolveOrDownload(localURL: localVideo, remoteString: asset.remoteVideoURL, ext: "mp4")
            defer { cleanupTemp(videoURL, keepIfEquals: localVideo) }
            try await saveVideo(url: videoURL)
            return "已保存视频到系统相册"

        case .staticImage:
            let imageURL = try await resolveOrDownload(localURL: localImage, remoteString: asset.remoteImageURL, ext: "jpg")
            defer { cleanupTemp(imageURL, keepIfEquals: localImage) }
            try await saveStaticImage(url: imageURL)
            return "已保存图片到系统相册"
        }
    }

    private static func resolveOrDownload(localURL: URL?, remoteString: String?, ext: String) async throws -> URL {
        if let localURL { return localURL }
        guard let remoteString, let remoteURL = URL(string: remoteString) else {
            throw PhotoSaveError.missingMedia
        }
        let (data, _) = try await URLSession.shared.data(from: remoteURL)
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("recall_save_\(UUID().uuidString).\(ext)")
        try data.write(to: tempURL, options: .atomic)
        return tempURL
    }

    private static func cleanupTemp(_ url: URL, keepIfEquals localURL: URL?) {
        guard url != localURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func ensurePhotoPermission() async -> Bool {
        let current = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if current == .authorized || current == .limited {
            return true
        }
        let updated = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        return updated == .authorized || updated == .limited
    }

    static func saveStaticImage(url: URL) async throws {
        guard await ensurePhotoPermission() else { throw PhotoSaveError.permissionDenied }
        let data = try Data(contentsOf: url)
        guard let image = UIImage(data: data) else {
            throw PhotoSaveError.exportFailed("无法解码图片")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }
    }

    static func saveVideo(url: URL) async throws {
        guard await ensurePhotoPermission() else { throw PhotoSaveError.permissionDenied }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }

    /// Pairs a still image + motion video with a shared Content Identifier so iOS Photos
    /// recognizes and stores it as a native Apple Live Photo.
    static func saveAsNativeLivePhoto(stillImageURL: URL, motionVideoURL: URL) async throws {
        guard await ensurePhotoPermission() else { throw PhotoSaveError.permissionDenied }

        let assetID = UUID().uuidString
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("LiveExport_\(assetID)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pairedPhotoURL = tempDir.appendingPathComponent("paired.jpg")
        let pairedVideoURL = tempDir.appendingPathComponent("paired.mov")

        try writePairedJPEG(from: stillImageURL, to: pairedPhotoURL, assetID: assetID)
        try await writePairedMOV(from: motionVideoURL, to: pairedVideoURL, assetID: assetID)

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let photoOptions = PHAssetResourceCreationOptions()
            photoOptions.shouldMoveFile = false
            request.addResource(with: .photo, fileURL: pairedPhotoURL, options: photoOptions)

            let videoOptions = PHAssetResourceCreationOptions()
            videoOptions.shouldMoveFile = false
            request.addResource(with: .pairedVideo, fileURL: pairedVideoURL, options: videoOptions)
        }
    }

    private static func writePairedJPEG(from sourceURL: URL, to destURL: URL, assetID: String) throws {
        let data = try Data(contentsOf: sourceURL)
        guard let uiImage = UIImage(data: data), let cgImage = uiImage.cgImage else {
            throw PhotoSaveError.exportFailed("无法读取静图帧")
        }
        guard let dest = CGImageDestinationCreateWithURL(destURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PhotoSaveError.exportFailed("创建 JPEG 输出失败")
        }

        let makerApple: [String: Any] = ["17": assetID]
        let properties: [String: Any] = [
            kCGImageDestinationLossyCompressionQuality as String: 0.95,
            kCGImagePropertyMakerAppleDictionary as String: makerApple
        ]
        CGImageDestinationAddImage(dest, cgImage, properties as CFDictionary)
        if !CGImageDestinationFinalize(dest) {
            throw PhotoSaveError.exportFailed("写入 Live Photo 元数据失败")
        }
    }

    private static func writePairedMOV(from sourceURL: URL, to destURL: URL, assetID: String) async throws {
        let asset = AVURLAsset(url: sourceURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            throw PhotoSaveError.exportFailed("动态轨道不包含视频流")
        }

        let reader = try AVAssetReader(asset: asset)
        let videoOutputSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        let videoReaderOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: videoOutputSettings)
        videoReaderOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoReaderOutput) else {
            throw PhotoSaveError.exportFailed("无法读取视频轨")
        }
        reader.add(videoReaderOutput)

        let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        var audioReaderOutput: AVAssetReaderTrackOutput?
        if let audioTrack = audioTracks.first {
            let out = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM
            ])
            if reader.canAdd(out) {
                reader.add(out)
                audioReaderOutput = out
            }
        }

        let writer = try AVAssetWriter(outputURL: destURL, fileType: .mov)

        // Content identifier metadata at file level
        let idItem = AVMutableMetadataItem()
        idItem.key = AVMetadataKey.quickTimeMetadataKeyContentIdentifier as NSString
        idItem.keySpace = .quickTimeMetadata
        idItem.value = assetID as NSString
        idItem.dataType = kCMMetadataBaseDataType_UTF8 as String
        writer.metadata = [idItem]

        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let width = max(Int(abs(naturalSize.width)), 2)
        let height = max(Int(abs(naturalSize.height)), 2)

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ])
        videoInput.transform = preferredTransform
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else {
            throw PhotoSaveError.exportFailed("无法创建 MOV 视频输入")
        }
        writer.add(videoInput)

        var audioInput: AVAssetWriterInput?
        if audioReaderOutput != nil {
            let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 2,
                AVSampleRateKey: 44100,
                AVEncoderBitRateKey: 128_000
            ])
            aIn.expectsMediaDataInRealTime = false
            if writer.canAdd(aIn) {
                writer.add(aIn)
                audioInput = aIn
            }
        }

        // Still-image-time timed metadata track required by Apple Photos Live Photo validator
        let metaSpec: [String: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/com.apple.quicktime.still-image-time",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8 as String
        ]
        var formatDesc: CMFormatDescription?
        CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [metaSpec] as CFArray,
            formatDescriptionOut: &formatDesc
        )

        var metadataAdaptor: AVAssetWriterInputMetadataAdaptor?
        if let formatDesc {
            let metaInput = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: formatDesc)
            let adaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metaInput)
            if writer.canAdd(metaInput) {
                writer.add(metaInput)
                metadataAdaptor = adaptor
            }
        }

        reader.startReading()
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        if let metadataAdaptor {
            let stillItem = AVMutableMetadataItem()
            stillItem.key = "com.apple.quicktime.still-image-time" as NSString
            stillItem.keySpace = .quickTimeMetadata
            stillItem.value = 0 as NSNumber
            stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String
            let timedGroup = AVTimedMetadataGroup(
                items: [stillItem],
                timeRange: CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 600))
            )
            metadataAdaptor.append(timedGroup)
            metadataAdaptor.assetWriterInput.markAsFinished()
        }

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let group = DispatchGroup()

            group.enter()
            let videoQueue = DispatchQueue(label: "recall.livephoto.video")
            videoInput.requestMediaDataWhenReady(on: videoQueue) {
                while videoInput.isReadyForMoreMediaData {
                    if let sample = videoReaderOutput.copyNextSampleBuffer() {
                        videoInput.append(sample)
                    } else {
                        videoInput.markAsFinished()
                        group.leave()
                        break
                    }
                }
            }

            if let audioInput, let audioReaderOutput {
                group.enter()
                let audioQueue = DispatchQueue(label: "recall.livephoto.audio")
                audioInput.requestMediaDataWhenReady(on: audioQueue) {
                    while audioInput.isReadyForMoreMediaData {
                        if let sample = audioReaderOutput.copyNextSampleBuffer() {
                            audioInput.append(sample)
                        } else {
                            audioInput.markAsFinished()
                            group.leave()
                            break
                        }
                    }
                }
            }

            group.notify(queue: .global()) {
                cont.resume()
            }
        }

        await writer.finishWriting()
        if writer.status == .failed {
            throw PhotoSaveError.exportFailed(writer.error?.localizedDescription ?? "MOV 写入失败")
        }
    }
}
