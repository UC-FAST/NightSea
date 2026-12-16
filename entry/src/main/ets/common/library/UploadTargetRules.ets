/** 上传入口可用的目标类型。 */
export enum UploadTargetKind {
  NONE = 0,
  CLOUD = 1,
  NAS = 2,
  BOTH = 3
}

/** 按云端/NAS 是否可用解析上传目标类型。 */
export function resolveUploadTargetKind(cloudEnabled: boolean, nasEnabled: boolean): UploadTargetKind {
  if (cloudEnabled && nasEnabled) {
    return UploadTargetKind.BOTH;
  }
  if (cloudEnabled) {
    return UploadTargetKind.CLOUD;
  }
  if (nasEnabled) {
    return UploadTargetKind.NAS;
  }
  return UploadTargetKind.NONE;
}

/** 上传目标类型对应的 Icon name（由 Icons.ets 映射到系统 SymbolGlyph）。 */
export function uploadTargetIconName(kind: UploadTargetKind): string {
  if (kind === UploadTargetKind.CLOUD) {
    return 'cloud-arrow-up';
  }
  if (kind === UploadTargetKind.NAS) {
    return 'externaldrive-3';
  }
  return 'upload';
}
