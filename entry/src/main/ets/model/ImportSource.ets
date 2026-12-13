/** 一次导入的来源描述；Picker/分享来源与 WebDAV 下载来源共用同一套导入循环。 */
export class ImportSource {
  /** 本地可读文件路径或 URI。 */
  uri: string = '';
  /** 去重键：Picker 为 dedupKey(uri)，WebDAV 为 dedupKey(webdav://...)。 */
  identityKey: string = '';
  /** 曲库文件夹分类；useFolderImport 为 true 时生效。 */
  folderName: string = '';
  /** 来源根（远端逻辑路径），用于 Song.sourceFolder。 */
  sourceFolder: string = '';
  size: number = 0;
  modifiedAt: number = 0;
  /** 写回 Song.sourcePath 的逻辑来源；空串表示保留本地路径。 */
  logicalSourcePath: string = '';
  /** 元数据没有标题时使用的展示标题（远端文件名去扩展名）。 */
  title: string = '';
  /** true 时调用 importAudioFromFolder，保留目录分类与远端来源。 */
  useFolderImport: boolean = false;
  copyToSandbox: boolean = true;
}
