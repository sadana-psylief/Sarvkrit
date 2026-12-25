import AppKit
import Photos

/// Reads a photo only after the user has granted access. A denied or not-yet-asked library is
/// never opened.
struct DockPhotoSource {
    var isAuthorized: Bool {
        PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized
            || PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited
    }

    var isDenied: Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .denied || status == .restricted
    }

    func request() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { _ in }
    }

    func latest() -> NSImage? {
        guard isAuthorized else { return nil }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 1
        guard let asset = PHAsset.fetchAssets(with: .image, options: options).firstObject else { return nil }
        let imageOptions = PHImageRequestOptions()
        imageOptions.isSynchronous = true
        imageOptions.deliveryMode = .opportunistic
        var image: NSImage?
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 240, height: 120),
            contentMode: .aspectFill,
            options: imageOptions
        ) { result, _ in
            image = result
        }
        return image
    }
}
