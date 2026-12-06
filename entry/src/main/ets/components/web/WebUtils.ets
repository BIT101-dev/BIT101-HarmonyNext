import photoAccessHelper from '@ohos.file.photoAccessHelper';
import picker from '@ohos.file.picker';

export async function handleFileSelect(event: OnShowFileSelectorEvent): Promise<void> {
  let files: string[] = [];
  try {
    const types = event.fileSelector.getAcceptType().map(type => type.toLowerCase());
    const maxSelectNumber = event.fileSelector.getMode() === FileSelectorMode.FileOpenMultipleMode ? 9 : 1;
    if (types.length > 0 && types.every(type => type.startsWith('image/'))) {
      const result = await new photoAccessHelper.PhotoViewPicker().select({
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE, maxSelectNumber,
      });
      files = result.photoUris;
    } else {
      files = await new picker.DocumentViewPicker().select({ maxSelectNumber });
    }
  } catch (_) { /* System picker cancellation returns an empty selection to the page. */ }
  event.result.handleFileList(files);
}
