import { common } from '@kit.AbilityKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { effectKit } from '@kit.ArkGraphics2D';
import { BusinessError } from '@kit.BasicServicesKit';
import { Song } from '../model/Song';
import { Logger } from '../common/Logger';
import { DefaultCoverService } from './DefaultCoverService';
import { fileExists, removeFileQuiet } from '../common/FileUtil';
import { formCardHash } from '../common/FormCardHash';
import { BACKGROUND_COVER_SATURATION, saturationColorMatrix } from '../common/BackgroundSaturation';

/** 桌面卡片展示所需的当前播放快照，主应用与卡片进程通过沙箱文件共享。 */
class CardSnapshot {
  title: string = '';
  artist: string = '';
  isPlaying: boolean = false;
  isFavorite: boolean = false;
  desktopLyricEnabled: boolean = false;
  loopMode: number = 2;
  lyric: string = '';
  nextLyric: string = '';
  hasSong: boolean = false;
  coverPath: string = '';
  coverKey: string = '';
  backdropKey: string = '';
}

/** 传给卡片页面的绑定数据，formImages 的 key 与卡片里 memory:// 的路径对应。 */
class CardBinding {
  title: string = '';
  artist: string = '';
  isPlaying: boolean = false;
  isFavorite: boolean = false;
  desktopLyricEnabled: boolean = false;
  loopMode: number = 2;
  lyric: string = '';
  nextLyric: string = '';
  hasSong: boolean = false;
  hasCover: boolean = false;
  hasBackdrop: boolean = false;
  coverKey: string = '';
  backdropKey: string = '';
  formImages: Record<string, number> = {};
}

/** 表单 id 与卡片模板名，用于把歌词更新定向到 4×4 卡片。 */
class FormTypeEntry {
  formId: string = '';
  formName: string = '';
}

const IDS_FILE: string = 'form-card-ids.json';
const TYPES_FILE: string = 'form-card-types.json';
const SNAPSHOT_FILE: string = 'form-card-state.json';
const BACKDROP_PREFIX: string = 'form-card-backdrop-';
/** 无封面歌曲使用固定的默认封面背景；更换默认图或背景滤镜变更时递增版本。 */
const DEFAULT_BACKDROP_KEY: string = 'default_v4';
const DEFAULT_COVER_KEY: string = 'default_cover_v2';


/**
 * 服务卡片数据同步：
 * - 卡片进程在 onAddForm 时登记 formId，主应用据此调用 formProvider.updateForm；
 * - 播放状态变化时写快照、生成毛玻璃封面并推送到所有已添加的卡片。
 */
export class FormCardService {
  /** 同步序号：后发起的更新优先，避免旧封面/旧状态后写完覆盖新状态。 */
  private static syncVersion: number = 0;
  /** 最近一次成功生成的毛玻璃背景 key，避免同一歌曲在播放/暂停时重复模糊。 */
  private static lastBackdropKey: string = '';
  private static lastBackdropReady: boolean = false;
  /** 默认封面 PNG 尚未就绪时只挂一次生成回调，避免每次状态同步都重复排队。 */
  private static defaultCoverPending: boolean = false;
  private static snapshotCache: CardSnapshot | undefined = undefined;
  private static snapshotStamp: string = '';
  private static formIdsCache: string[] | undefined = undefined;
  private static formIdsStamp: string = '';
  private static formTypesCache: FormTypeEntry[] | undefined = undefined;
  private static formTypesStamp: string = '';

  static addFormId(context: common.Context, formId: string): void {
    const ids: string[] = FormCardService.readFormIds(context).slice();
    if (ids.indexOf(formId) >= 0) {
      return;
    }
    ids.push(formId);
    FormCardService.writeFormIdsCache(context, ids);
  }

  static removeFormId(context: common.Context, formId: string): void {
    const ids: string[] = FormCardService.readFormIds(context);
    const remain: string[] = [];
    for (let i = 0; i < ids.length; i++) {
      if (ids[i] !== formId) {
        remain.push(ids[i]);
      }
    }
    FormCardService.writeFormIdsCache(context, remain);
    FormCardService.removeFormType(context, formId);
  }

  static recordFormType(context: common.Context, formId: string, formName: string): void {
    if (formId.length === 0 || formName.length === 0) {
      return;
    }
    const entries: FormTypeEntry[] = FormCardService.readFormTypes(context).slice();
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].formId === formId) {
        const updated: FormTypeEntry = new FormTypeEntry();
        updated.formId = formId;
        updated.formName = formName;
        entries[i] = updated;
        FormCardService.writeFormTypesCache(context, entries);
        return;
      }
    }
    const entry: FormTypeEntry = new FormTypeEntry();
    entry.formId = formId;
    entry.formName = formName;
    entries.push(entry);
    FormCardService.writeFormTypesCache(context, entries);
  }

  static removeFormType(context: common.Context, formId: string): void {
    const entries: FormTypeEntry[] = FormCardService.readFormTypes(context);
    const remain: FormTypeEntry[] = [];
    for (let i = 0; i < entries.length; i++) {
      if (entries[i].formId !== formId) {
        remain.push(entries[i]);
      }
    }
    FormCardService.writeFormTypesCache(context, remain);
  }

  private static readFormTypes(context: common.Context): FormTypeEntry[] {
    const stamp: string = FormCardService.fileStamp(context, TYPES_FILE);
    const cached: FormTypeEntry[] | undefined = FormCardService.formTypesCache;
    if (cached !== undefined && FormCardService.formTypesStamp === stamp) {
      return cached;
    }
    const raw: string = FormCardService.readText(context, TYPES_FILE);
    let result: FormTypeEntry[] = [];
    if (raw.length > 0) {
      try {
        const parsed: FormTypeEntry[] = JSON.parse(raw) as FormTypeEntry[];
        for (let i = 0; i < parsed.length; i++) {
          if (typeof parsed[i].formId === 'string' && typeof parsed[i].formName === 'string' &&
            parsed[i].formId.length > 0 && parsed[i].formName.length > 0) {
            const entry: FormTypeEntry = new FormTypeEntry();
            entry.formId = parsed[i].formId;
            entry.formName = parsed[i].formName;
            result.push(entry);
          }
        }
      } catch (err) {
        result = [];
      }
    }
    FormCardService.formTypesCache = result;
    FormCardService.formTypesStamp = stamp;
    return result;
  }

  /** 只更新歌词文本，不重发封面/背景图片，避免逐句刷新时的图片 IO。 */
  static updateLyric(context: common.Context | undefined, lyric: string, nextLyric: string): void {
    if (context === undefined) {
      return;
    }
    const snapshot: CardSnapshot = FormCardService.copySnapshot(FormCardService.readSnapshot(context));
    snapshot.lyric = lyric;
    snapshot.nextLyric = nextLyric;
    FormCardService.writeSnapshotCache(context, snapshot);
    const ids: string[] = FormCardService.readFormIds(context);
    if (ids.length === 0) {
      return;
    }
    const types: FormTypeEntry[] = FormCardService.readFormTypes(context);
    const targets: string[] = [];
    for (let i = 0; i < types.length; i++) {
      const isLyricCard: boolean = types[i].formName === 'music_large_card' ||
        types[i].formName === 'music_lyric_card';
      if (isLyricCard && ids.indexOf(types[i].formId) >= 0) {
        targets.push(types[i].formId);
      }
    }
    // 旧版本添加的 4×4 卡片没有类型记录，退化为全部卡片文本更新。
    const updateIds: string[] = targets.length > 0 ? targets : ids;
    const binding: CardBinding = FormCardService.buildBinding(snapshot);
    binding.hasCover = snapshot.coverKey.length > 0;
    binding.hasBackdrop = snapshot.backdropKey.length > 0;
    try {
      const data: formBindingData.FormBindingData = formBindingData.createFormBindingData(binding);
      for (let i = 0; i < updateIds.length; i++) {
        formProvider.updateForm(updateIds[i], data).catch((err: BusinessError) => {
          Logger.warn('Form', `lyric update ${updateIds[i]} failed: ${err.message}`);
        });
      }
    } catch (err) {
      const error = err as BusinessError;
      Logger.warn('Form', `lyric update failed: ${error.message}`);
    }
  }

  static readFormIds(context: common.Context): string[] {
    const stamp: string = FormCardService.fileStamp(context, IDS_FILE);
    const cached: string[] | undefined = FormCardService.formIdsCache;
    if (cached !== undefined && FormCardService.formIdsStamp === stamp) {
      return cached;
    }
    const raw: string = FormCardService.readText(context, IDS_FILE);
    let result: string[] = [];
    if (raw.length > 0) {
      try {
        const parsed: string[] = JSON.parse(raw) as string[];
        for (let i = 0; i < parsed.length; i++) {
          if (typeof parsed[i] === 'string' && parsed[i].length > 0) {
            result.push(parsed[i]);
          }
        }
      } catch (err) {
        result = [];
      }
    }
    FormCardService.formIdsCache = result;
    FormCardService.formIdsStamp = stamp;
    return result;
  }

  /** 播放歌曲、播放状态或收藏状态变化时调用。 */
  static publishPlaybackStateToWidgets(context: common.Context | undefined, song: Song | undefined, isPlaying: boolean,
    isFavorite: boolean, desktopLyricEnabled: boolean, loopMode: number, lyric: string,
    nextLyric: string): void {
    if (context === undefined) {
      return;
    }
    const snapshot: CardSnapshot =
      FormCardService.buildSnapshot(context, song, isPlaying, isFavorite, desktopLyricEnabled, loopMode,
        lyric, nextLyric);
    FormCardService.writeSnapshotCache(context, snapshot);
    if (snapshot.coverPath.length === 0) {
      FormCardService.prepareDefaultCover(context);
    }
    const ids: string[] = FormCardService.readFormIds(context);
    if (ids.length === 0) {
      return;
    }
    const version: number = ++FormCardService.syncVersion;
    const backdropKey: string = snapshot.backdropKey;
    const needBackdrop: boolean = backdropKey.length > 0 &&
      (backdropKey !== FormCardService.lastBackdropKey || !FormCardService.lastBackdropReady);
    if (!needBackdrop) {
      FormCardService.push(context, ids, snapshot, FormCardService.lastBackdropReady, version)
        .catch((err: BusinessError) => {
          Logger.warn('Form', `update failed: ${err.message}`);
        });
      return;
    }
    FormCardService.refreshBackdrop(context, snapshot.coverPath, backdropKey)
      .then((hasBackdrop: boolean) => {
        if (version === FormCardService.syncVersion) {
          FormCardService.lastBackdropKey = backdropKey;
          FormCardService.lastBackdropReady = hasBackdrop;
        }
        if (version !== FormCardService.syncVersion) {
          return;
        }
        FormCardService.push(context, ids, snapshot, hasBackdrop, version).then(() => {
          if (!hasBackdrop || version !== FormCardService.syncVersion || backdropKey.length === 0) {
            return;
          }
          FormCardService.cleanupBackdrops(context,
            FormCardService.backdropPath(context, backdropKey));
        }).catch((err: BusinessError) => {
          Logger.warn('Form', `update failed: ${err.message}`);
        });
      });
  }

  /** 卡片进程创建卡片时调用，直接返回当前快照、封面与毛玻璃背景。 */
  static createBinding(context: common.Context): formBindingData.FormBindingData {
    const snapshot: CardSnapshot = FormCardService.copySnapshot(FormCardService.readSnapshot(context));
    FormCardService.applyDefaultCover(context, snapshot);
    const binding: CardBinding = FormCardService.buildBinding(snapshot);
    if (binding.coverKey.length === 0 && snapshot.coverPath.length > 0) {
      binding.coverKey = 'cover';
      binding.backdropKey = 'backdrop';
    }
    const cover: fileIo.File | undefined = binding.coverKey.length > 0
      ? FormCardService.openCover(snapshot.coverPath) : undefined;
    if (cover !== undefined) {
      binding.formImages[binding.coverKey] = cover.fd;
      binding.hasCover = true;
    }
    const backdrop: fileIo.File | undefined = binding.backdropKey.length > 0
      ? FormCardService.openCover(FormCardService.backdropPath(context, binding.backdropKey))
      : undefined;
    if (backdrop !== undefined) {
      binding.formImages[binding.backdropKey] = backdrop.fd;
      binding.hasBackdrop = true;
    }
    return formBindingData.createFormBindingData(binding);
  }

  /** 卡片添加时若背景尚未生成，异步补齐并只推送到新卡片。 */
  static repairBackdrop(context: common.Context, formId: string): void {
    const snapshot: CardSnapshot = FormCardService.copySnapshot(FormCardService.readSnapshot(context));
    FormCardService.applyDefaultCover(context, snapshot);
    const key: string = snapshot.backdropKey;
    if (key.length === 0 || snapshot.coverPath.length === 0 ||
      fileExists(FormCardService.backdropPath(context, key))) {
      return;
    }
    FormCardService.refreshBackdrop(context, snapshot.coverPath, key)
      .then((hasBackdrop: boolean) => {
        if (!hasBackdrop) {
          return;
        }
        FormCardService.push(context, [formId], snapshot, true, ++FormCardService.syncVersion)
          .catch((err: BusinessError) => {
            Logger.warn('Form', `backdrop repair push failed: ${err.message}`);
          });
      })
      .catch((err: BusinessError) => {
        Logger.warn('Form', `backdrop repair failed: ${err.message}`);
      });
  }

  private static readSnapshot(context: common.Context): CardSnapshot {
    const stamp: string = FormCardService.fileStamp(context, SNAPSHOT_FILE);
    const cached: CardSnapshot | undefined = FormCardService.snapshotCache;
    if (cached !== undefined && FormCardService.snapshotStamp === stamp) {
      return cached;
    }
    const raw: string = FormCardService.readText(context, SNAPSHOT_FILE);
    const snapshot: CardSnapshot = FormCardService.parseSnapshot(raw);
    FormCardService.snapshotCache = snapshot;
    FormCardService.snapshotStamp = stamp;
    return snapshot;
  }

  private static parseSnapshot(raw: string): CardSnapshot {
    if (raw.length === 0) {
      return new CardSnapshot();
    }
    try {
      const parsed: CardSnapshot = JSON.parse(raw) as CardSnapshot;
      const snapshot: CardSnapshot = new CardSnapshot();
      if (typeof parsed.title === 'string') {
        snapshot.title = parsed.title;
      }
      if (typeof parsed.artist === 'string') {
        snapshot.artist = parsed.artist;
      }
      if (typeof parsed.coverPath === 'string') {
        snapshot.coverPath = parsed.coverPath;
      }
      if (typeof parsed.coverKey === 'string') {
        snapshot.coverKey = parsed.coverKey;
      }
      if (typeof parsed.backdropKey === 'string') {
        snapshot.backdropKey = parsed.backdropKey;
      }
      snapshot.hasSong = parsed.hasSong === true;
      snapshot.isPlaying = parsed.isPlaying === true;
      snapshot.isFavorite = parsed.isFavorite === true;
      snapshot.desktopLyricEnabled = parsed.desktopLyricEnabled === true;
      snapshot.loopMode = typeof parsed.loopMode === 'number' ? parsed.loopMode : 2;
      if (typeof parsed.lyric === 'string') {
        snapshot.lyric = parsed.lyric;
      }
      if (typeof parsed.nextLyric === 'string') {
        snapshot.nextLyric = parsed.nextLyric;
      }
      return snapshot;
    } catch (err) {
      return new CardSnapshot();
    }
  }

  private static copySnapshot(source: CardSnapshot): CardSnapshot {
    const snapshot: CardSnapshot = new CardSnapshot();
    snapshot.title = source.title;
    snapshot.artist = source.artist;
    snapshot.isPlaying = source.isPlaying;
    snapshot.isFavorite = source.isFavorite;
    snapshot.desktopLyricEnabled = source.desktopLyricEnabled;
    snapshot.loopMode = source.loopMode;
    snapshot.lyric = source.lyric;
    snapshot.nextLyric = source.nextLyric;
    snapshot.hasSong = source.hasSong;
    snapshot.coverPath = source.coverPath;
    snapshot.coverKey = source.coverKey;
    snapshot.backdropKey = source.backdropKey;
    return snapshot;
  }

  private static buildSnapshot(context: common.Context, song: Song | undefined, isPlaying: boolean,
    isFavorite: boolean, desktopLyricEnabled: boolean, loopMode: number, lyric: string,
    nextLyric: string): CardSnapshot {
    const snapshot: CardSnapshot = new CardSnapshot();
    if (song !== undefined) {
      snapshot.title = song.title;
      snapshot.artist = song.artist;
      snapshot.coverPath = song.coverPath;
      snapshot.hasSong = true;
      if (song.coverPath.length > 0) {
        const seed: string = `${song.id}|${song.coverPath}`;
        snapshot.coverKey = `cover_${formCardHash(seed)}`;
        snapshot.backdropKey = `backdrop_${formCardHash(seed)}_v3`;
      } else {
        snapshot.backdropKey = DEFAULT_BACKDROP_KEY;
      }
    }
    snapshot.isPlaying = isPlaying;
    snapshot.isFavorite = isFavorite;
    snapshot.desktopLyricEnabled = desktopLyricEnabled;
    snapshot.loopMode = loopMode;
    snapshot.lyric = lyric;
    snapshot.nextLyric = nextLyric;
    FormCardService.applyDefaultCover(context, snapshot);
    return snapshot;
  }

  /** 默认封面由主应用运行时生成；文件就绪后卡片直接读取，不再回退到图片资源。 */
  private static applyDefaultCover(context: common.Context, snapshot: CardSnapshot): void {
    if (snapshot.coverPath.length > 0 && fileExists(snapshot.coverPath)) {
      return;
    }
    // 旧快照可能指向已删除的默认图或失效封面，先清空再回退到当前生成图。
    snapshot.coverPath = '';
    snapshot.coverKey = '';
    const path: string = DefaultCoverService.defaultPngPath(context);
    if (!fileExists(path)) {
      return;
    }
    snapshot.coverPath = path;
    snapshot.coverKey = DEFAULT_COVER_KEY;
    if (snapshot.hasSong) {
      snapshot.backdropKey = DEFAULT_BACKDROP_KEY;
    }
  }

  /** 默认 PNG 尚未生成时挂一次回调；就绪后基于最新快照补推封面与背景。 */
  private static prepareDefaultCover(context: common.Context): void {
    if (FormCardService.defaultCoverPending) {
      return;
    }
    FormCardService.defaultCoverPending = true;
    DefaultCoverService.getInstance().ensurePngFile(context)
      .then((path: string) => {
        FormCardService.defaultCoverPending = false;
        if (path.length === 0) {
          return;
        }
        FormCardService.applyDefaultCoverAndPush(context)
          .catch((err: BusinessError) => {
            Logger.warn('Form', `default cover refresh failed: ${err.message}`);
          });
      })
      .catch((err: BusinessError) => {
        FormCardService.defaultCoverPending = false;
        Logger.warn('Form', `default cover failed: ${err.message}`);
      });
  }

  /**
   * 生成完成后重新读取最新快照再推送，避免用旧的播放状态覆盖用户刚做的操作。
   */
  private static async applyDefaultCoverAndPush(context: common.Context): Promise<void> {
    const snapshot: CardSnapshot = FormCardService.copySnapshot(FormCardService.readSnapshot(context));
    if (snapshot.coverPath.length > 0 && fileExists(snapshot.coverPath)) {
      return;
    }
    FormCardService.applyDefaultCover(context, snapshot);
    if (snapshot.coverPath.length === 0) {
      return;
    }
    FormCardService.writeSnapshotCache(context, snapshot);
    const ids: string[] = FormCardService.readFormIds(context);
    if (ids.length === 0) {
      return;
    }
    const version: number = ++FormCardService.syncVersion;
    const backdropKey: string = snapshot.backdropKey;
    const hasBackdrop: boolean =
      await FormCardService.refreshBackdrop(context, snapshot.coverPath, backdropKey);
    if (version !== FormCardService.syncVersion) {
      return;
    }
    FormCardService.lastBackdropKey = backdropKey;
    FormCardService.lastBackdropReady = hasBackdrop;
    await FormCardService.push(context, ids, snapshot, hasBackdrop, version);
    if (hasBackdrop && version === FormCardService.syncVersion && backdropKey.length > 0) {
      FormCardService.cleanupBackdrops(context,
        FormCardService.backdropPath(context, backdropKey));
    }
  }

  private static buildBinding(snapshot: CardSnapshot): CardBinding {
    const binding: CardBinding = new CardBinding();
    binding.title = snapshot.title;
    binding.artist = snapshot.artist;
    binding.isPlaying = snapshot.isPlaying;
    binding.isFavorite = snapshot.isFavorite;
    binding.desktopLyricEnabled = snapshot.desktopLyricEnabled;
    binding.loopMode = snapshot.loopMode;
    binding.lyric = snapshot.lyric;
    binding.nextLyric = snapshot.nextLyric;
    binding.hasSong = snapshot.hasSong;
    binding.coverKey = snapshot.coverKey;
    binding.backdropKey = snapshot.backdropKey;
    return binding;
  }

  private static async push(context: common.Context, ids: string[], snapshot: CardSnapshot,
    hasBackdrop: boolean, version: number): Promise<void> {
    if (version !== FormCardService.syncVersion) {
      return;
    }
    let cover: fileIo.File | undefined = undefined;
    let backdrop: fileIo.File | undefined = undefined;
    try {
      const binding: CardBinding = FormCardService.buildBinding(snapshot);
      if (binding.coverKey.length > 0) {
        cover = FormCardService.openCover(snapshot.coverPath);
        if (cover !== undefined) {
          binding.formImages[binding.coverKey] = cover.fd;
          binding.hasCover = true;
        }
      }
      if (hasBackdrop && binding.backdropKey.length > 0) {
        backdrop = FormCardService.openCover(FormCardService.backdropPath(context, binding.backdropKey));
        if (backdrop !== undefined) {
          binding.formImages[binding.backdropKey] = backdrop.fd;
          binding.hasBackdrop = true;
        }
      }
      const data: formBindingData.FormBindingData = formBindingData.createFormBindingData(binding);
      for (let i = 0; i < ids.length; i++) {
        if (version !== FormCardService.syncVersion) {
          return;
        }
        try {
          await formProvider.updateForm(ids[i], data);
        } catch (err) {
          // 单张卡片失败不影响其他卡片
          const error = err as BusinessError;
          Logger.warn('Form', `update ${ids[i]} failed: ${error.message}`);
        }
      }
    } catch (err) {
      const error = err as BusinessError;
      Logger.warn('Form', `push failed: ${error.message}`);
    } finally {
      FormCardService.closeFile(cover);
      FormCardService.closeFile(backdrop);
    }
  }

  /** 用专辑封面或代码生成的默认封面生成高斯模糊并降饱和的背景。 */
  private static async refreshBackdrop(context: common.Context, coverPath: string,
    key: string): Promise<boolean> {
    if (key.length === 0 || coverPath.length === 0) {
      return false;
    }
    let source: image.ImageSource | undefined = undefined;
    let pixelMap: image.PixelMap | undefined = undefined;
    let blurred: image.PixelMap | undefined = undefined;
    let packer: image.ImagePacker | undefined = undefined;
    try {
      source = image.createImageSource(coverPath);
      const options: image.DecodingOptions = { desiredSize: { width: 256, height: 256 } };
      pixelMap = await source.createPixelMap(options);
      const filter: effectKit.Filter = effectKit.createEffect(pixelMap);
      filter.blur(40);
      filter.setColorMatrix(saturationColorMatrix(BACKGROUND_COVER_SATURATION));
      blurred = await filter.getEffectPixelMap();
      packer = image.createImagePacker();
      const buffer: ArrayBuffer = await packer.packToData(blurred, { format: 'image/jpeg', quality: 92 });
      const path: string = FormCardService.backdropPath(context, key);
      const file = fileIo.openSync(path,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(file.fd, buffer);
      } finally {
        fileIo.closeSync(file);
      }
      return true;
    } catch (err) {
      Logger.warn('Form', `backdrop failed: ${(err as BusinessError).message}`);
      return false;
    } finally {
      if (packer !== undefined) {
        try {
          await packer.release();
        } catch (err) { // silent-ok: 释放图片打包器失败不影响已生成文件
        }
      }
      if (blurred !== undefined) {
        try {
          await blurred.release();
        } catch (err) { // silent-ok: 释放模糊位图失败不影响已生成文件
        }
      }
      if (pixelMap !== undefined) {
        try {
          await pixelMap.release();
        } catch (err) { // silent-ok: 释放封面位图失败不影响已生成文件
        }
      }
      if (source !== undefined) {
        try {
          await source.release();
        } catch (err) { // silent-ok: 释放图像源失败不影响已生成文件
        }
      }
    }
  }

  private static backdropPath(context: common.Context, key: string): string {
    return `${context.filesDir}/${BACKDROP_PREFIX}${key}.jpg`;
  }

  /** 只保留当前歌曲的毛玻璃底图，删除历史文件。 */
  private static cleanupBackdrops(context: common.Context, keepPath: string): void {
    try {
      const names: string[] = fileIo.listFileSync(context.filesDir);
      for (let i = 0; i < names.length; i++) {
        if (!names[i].startsWith(BACKDROP_PREFIX)) {
          continue;
        }
        const full: string = `${context.filesDir}/${names[i]}`;
        if (full === keepPath) {
          continue;
        }
        removeFileQuiet(full);
      }
    } catch (err) { // silent-ok: 卡片目录不可读时跳过清理
    }
  }

  private static closeFile(file: fileIo.File | undefined): void {
    if (file === undefined) {
      return;
    }
    try {
      fileIo.closeSync(file);
    } catch (err) { // silent-ok: 文件已关闭时忽略重复关闭
    }
  }

  private static openCover(path: string): fileIo.File | undefined {
    if (path.length === 0) {
      return undefined;
    }
    try {
      return fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
    } catch (err) {
      Logger.warn('Form', `open image failed: ${(err as BusinessError).message}`);
      return undefined;
    }
  }

  private static fileStamp(context: common.Context, name: string): string {
    try {
      const stat: fileIo.Stat = fileIo.statSync(`${context.filesDir}/${name}`);
      return `${stat.size}_${stat.mtime}`;
    } catch (err) {
      return '';
    }
  }

  private static writeSnapshotCache(context: common.Context, snapshot: CardSnapshot): void {
    if (FormCardService.writeText(context, SNAPSHOT_FILE, JSON.stringify(snapshot))) {
      FormCardService.snapshotCache = snapshot;
      FormCardService.snapshotStamp = FormCardService.fileStamp(context, SNAPSHOT_FILE);
    }
  }

  private static writeFormIdsCache(context: common.Context, ids: string[]): void {
    if (FormCardService.writeText(context, IDS_FILE, JSON.stringify(ids))) {
      FormCardService.formIdsCache = ids;
      FormCardService.formIdsStamp = FormCardService.fileStamp(context, IDS_FILE);
    }
  }

  private static writeFormTypesCache(context: common.Context, entries: FormTypeEntry[]): void {
    if (FormCardService.writeText(context, TYPES_FILE, JSON.stringify(entries))) {
      FormCardService.formTypesCache = entries;
      FormCardService.formTypesStamp = FormCardService.fileStamp(context, TYPES_FILE);
    }
  }

  private static readText(context: common.Context, name: string): string {
    try {
      const path: string = `${context.filesDir}/${name}`;
      return fileIo.readTextSync(path);
    } catch (err) {
      return '';
    }
  }

  private static writeText(context: common.Context, name: string, content: string): boolean {
    const path: string = `${context.filesDir}/${name}`;
    const temp: string = `${path}.tmp`;
    try {
      const file = fileIo.openSync(temp,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      let written: number = 0;
      try {
        written = fileIo.writeSync(file.fd, content);
      } finally {
        fileIo.closeSync(file);
      }
      if (written <= 0) {
        throw new Error('empty write');
      }
      fileIo.renameSync(temp, path);
      return true;
    } catch (err) {
      try {
        fileIo.unlinkSync(temp);
      } catch (removeErr) { // silent-ok: 临时文件不存在时无需清理
      }
      Logger.warn('Form', `write ${name} failed: ${(err as BusinessError).message}`);
      return false;
    }
  }
}
