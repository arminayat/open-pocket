import UIKit
import UniformTypeIdentifiers

/// The system's folder picker: iCloud Drive, On My iPhone (where Obsidian keeps its vaults) and other apps' folders.
final class FolderPicker: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
  private var done: ((URL?) -> Void)?

  func present(over controller: UIViewController, done: @escaping (URL?) -> Void) {
    self.done?(nil)
    self.done = done
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
    picker.delegate = self
    picker.presentationController?.delegate = self
    controller.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(urls.first) }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(nil) }
  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish(nil) }

  private func finish(_ url: URL?) {
    let done = done
    self.done = nil
    done?(url)
  }
}
