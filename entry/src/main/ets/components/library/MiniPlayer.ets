import { Theme } from '../../common/Theme';
import { VisualLevel } from '../../common/VisualLevel';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { CoverArt } from '../CoverArt';
import { MiniProgressRing } from './MiniProgressRing';
import { PlayCircle } from '../PlayCircle';
import { TapButton } from '../TapButton';
import {
  MINI_PLAYER_HORIZONTAL_GAP, MINI_PLAYER_LIFT, MINI_PLAYER_TRAILING_GAP, MINI_PLAYER_VERTICAL_PADDING,
  PLAYER_GLASS_BRIGHTNESS, PLAYER_GLASS_SATURATION
} from '../../common/library/LibraryConstants';

const MINI_RING_OUTSET: number = 2;
const SWIPE_COMMIT_RATIO: number = 0.39;
const SWIPE_MIN_THRESHOLD: number = 24;
const SWIPE_ANIM_MS: number = 180;
const SWIPE_SETTLE_MS: number = 160;

@Component
export struct MiniPlayer {
  @ObjectLink vm: PlayerViewModel;
  @Prop title: string = '';
  @Prop artist: string = '';
  @Prop cover: string = '';
  @Prop miniCoverHidden: boolean = false;
  @Prop @Watch('onCurrentSongChanged') currentSongId: string = '';
  /** 封面版本：云端/联网封面落盘后驱动迷你封面重建。 */
  @StorageProp('coverVersion') private coverVersionMirror: number = 0;
  @State private textWidth: number = 0;
  @State private swipeOffsetX: number = 0;
  private swipeAnimating: boolean = false;
  onOpenPlayer: () => void = () => {};
  onOpenQueue: () => void = () => {};
  onCoverArea: (x: number, y: number, size: number) => void = () => {};

  aboutToAppear(): void {
    const song: Song | undefined = this.vm.currentSong();
    Logger.info('MINI_DEBUG', `mini player appeared song=${song !== undefined ? song.id : ''}`);
  }

  private onCurrentSongChanged(): void {
    this.resetSwipe();
  }

  private resetSwipe(): void {
    this.swipeOffsetX = 0;
    this.swipeAnimating = false;
  }

  private hasTextWidth(): boolean {
    return this.textWidth > 0 && !Number.isNaN(this.textWidth);
  }

  private updateSwipe(offsetX: number): void {
    if (this.swipeAnimating) {
      return;
    }
    const limit: number = this.hasTextWidth() ? this.textWidth : 10000;
    this.swipeOffsetX = Math.max(-limit, Math.min(limit, offsetX));
  }

  private finishSwipe(): void {
    if (this.swipeAnimating) {
      return;
    }
    const threshold: number = this.hasTextWidth()
      ? Math.max(SWIPE_MIN_THRESHOLD, this.textWidth * SWIPE_COMMIT_RATIO)
      : 60;
    if (this.swipeOffsetX <= -threshold) {
      this.commitSwipe(1);
      return;
    }
    if (this.swipeOffsetX >= threshold) {
      this.commitSwipe(-1);
      return;
    }
    this.settleSwipe();
  }

  private settleSwipe(): void {
    if (this.swipeAnimating) {
      return;
    }
    this.getUIContext().animateTo({
      duration: SWIPE_SETTLE_MS,
      curve: Theme.EASE
    }, () => {
      this.swipeOffsetX = 0;
    });
  }

  private commitSwipe(step: number): void {
    if (this.swipeAnimating) {
      return;
    }
    if (!this.hasTextWidth()) {
      if (step > 0) {
        this.vm.next();
      } else {
        this.vm.previousTrack();
      }
      this.resetSwipe();
      return;
    }
    this.swipeAnimating = true;
    const sourceSongId: string = this.currentSongId;
    const target: number = step > 0 ? -this.textWidth : this.textWidth;
    this.getUIContext().animateTo({
      duration: SWIPE_ANIM_MS,
      curve: Theme.EASE,
      onFinish: () => {
        if (this.currentSongId !== sourceSongId) {
          this.resetSwipe();
          return;
        }
        if (step > 0) {
          this.vm.next();
        } else {
          this.vm.previousTrack();
        }
        this.resetSwipe();
      }
    }, () => {
      this.swipeOffsetX = target;
    });
  }

  private currentTitleForUi(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? I18n.displaySongTitle(song.title) : this.title;
  }

  private currentArtistForUi(): string {
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? I18n.displayArtist(song.artist) : this.artist;
  }

  /** 当前歌曲封面路径实时读取：封面补全时 coverVersion 变化会重跑 build 并拿到新路径。 */
  private currentCoverForUi(): string {
    if (this.coverVersionMirror < 0) {
      return '';
    }
    const song: Song | undefined = this.vm.currentSong();
    return song !== undefined ? song.coverPath : this.cover;
  }

  private previousSong(): Song | undefined {
    return this.vm.peekPreviousSong();
  }

  private nextSong(): Song | undefined {
    return this.vm.peekNextSong();
  }

  private previousTitle(): string {
    const song: Song | undefined = this.previousSong();
    return song !== undefined ? I18n.displaySongTitle(song.title) : '';
  }

  private previousArtist(): string {
    const song: Song | undefined = this.previousSong();
    return song !== undefined ? I18n.displayArtist(song.artist) : '';
  }

  private nextTitle(): string {
    const song: Song | undefined = this.nextSong();
    return song !== undefined ? I18n.displaySongTitle(song.title) : '';
  }

  private nextArtist(): string {
    const song: Song | undefined = this.nextSong();
    return song !== undefined ? I18n.displayArtist(song.artist) : '';
  }

  private ringSize(): number {
    return Theme.MINI_COVER + MINI_RING_OUTSET * 2;
  }

  @Builder
  SongInfo(title: string, artist: string, current: boolean) {
    Column({ space: 3 }) {
      if (current) {
        Text(title)
          .width('100%')
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .marqueeOptions({
            start: !this.swipeAnimating && Math.abs(this.swipeOffsetX) < 0.5,
            fadeout: true
          })
        Text(artist)
          .width('100%')
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      } else {
        Text(title)
          .width('100%')
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(artist)
          .width('100%')
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .accessibilityLevel(current ? 'auto' : 'no')
    .accessibilityGroup(current)
  }

  build() {
    Column() {
      Row() {
        Stack() {
          CoverArt({
            path: this.currentCoverForUi(),
            dimension: Theme.MINI_COVER,
            radius: Theme.MINI_COVER_RADIUS,
            showBorder: false,
            contentScale: Theme.MINI_COVER_CONTENT_SCALE,
            version: this.coverVersionMirror,
            clearOnPathChange: true,
            fadeOnPathChange: true
          })

          MiniProgressRing({ vm: this.vm, ringSize: this.ringSize() })
        }
        .width(Theme.MINI_COVER)
        .height(Theme.MINI_COVER)
        // 保持封面与文本原有 12vp 间距。
        .margin({ right: 12 })
        .opacity(this.miniCoverHidden ? 0 : 1)
        .accessibilityLevel('no')
        .onAreaChange((oldValue: Area, newValue: Area) => {
          this.onCoverArea(
            Number(newValue.globalPosition.x),
            Number(newValue.globalPosition.y) - MINI_PLAYER_LIFT,
            Theme.MINI_COVER
          );
        })
        .onClick(() => {
          this.onOpenPlayer();
        })

        Stack({ alignContent: Alignment.TopStart }) {
          if (this.hasTextWidth() && Math.abs(this.swipeOffsetX) > 0.01) {
            Column() {
              this.SongInfo(this.previousTitle(), this.previousArtist(), false)
            }
            .width('100%')
            .translate({ x: -this.textWidth + this.swipeOffsetX })

            Column() {
              this.SongInfo(this.nextTitle(), this.nextArtist(), false)
            }
            .width('100%')
            .translate({ x: this.textWidth + this.swipeOffsetX })
          }

          Column({ space: 3 }) {
            Text(this.currentTitleForUi())
              .width('100%')
              .fontSize(Theme.F_LIST_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(Theme.TEXT_1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.MARQUEE })
              .marqueeOptions({
                start: !this.swipeAnimating && Math.abs(this.swipeOffsetX) < 0.5,
                fadeout: true
              })
            Text(this.currentArtistForUi())
              .width('100%')
              .fontSize(Theme.F_SECONDARY)
              .fontColor(Theme.TEXT_2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .translate({ x: this.swipeOffsetX })
          .accessibilityGroup(true)
        }
        .layoutWeight(1)
        .clip(true)
        .onAreaChange((_oldValue: Area, newValue: Area) => {
          const measured: number = Number(newValue.width);
          if (!Number.isNaN(measured) && measured > 0) {
            this.textWidth = measured;
            this.swipeOffsetX = Math.max(-this.textWidth, Math.min(this.textWidth, this.swipeOffsetX));
          }
        })
        .accessibilityGroup(true)
        .accessibilityDescription(I18n.t('open_player_a11y'))
        .onClick(() => {
          this.onOpenPlayer();
        })

        PlayCircle({
          diameter: Theme.CONTROL_VISUAL_SIZE,
          hitSize: Theme.HIT_SIZE,
          playing: this.vm.isPlaying,
          onTap: () => {
            this.vm.toggle();
          }
        })
          // 36vp 圆圈外有 2vp 热区余量，视觉上仍保持文本到圆圈的 14vp 间距。
          .margin({ left: 12 })

        TapButton({
          iconName: 'next',
          hitSize: Theme.HIT_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: 24,
          color: Theme.TEXT_1,
          accessibilityLabel: I18n.t('next_track'),
          onTap: () => {
            this.vm.next();
          }
        })
          // 圆圈右余量 2 + 图标左余量 8 + 8 = 18vp 视觉净距。
          .margin({ left: 8 })

        TapButton({
          iconName: 'play-queue',
          hitSize: Theme.HIT_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: 22,
          color: Theme.TEXT_1,
          accessibilityLabel: I18n.t('play_queue_title'),
          onTap: () => {
            this.onOpenQueue();
          }
        })
          // 下一首图标右余量 8 + 队列图标左余量 9 + 1 = 18vp 视觉净距。
          .margin({ left: 1 })
      }
      .width('100%')
      .padding({
        left: MINI_PLAYER_HORIZONTAL_GAP,
        right: MINI_PLAYER_TRAILING_GAP,
        top: MINI_PLAYER_VERTICAL_PADDING,
        bottom: MINI_PLAYER_VERTICAL_PADDING
      })
    }
    .width('100%')
    .height(Theme.MINI_PLAYER_HEIGHT)
    // 背景模糊交给系统 backgroundEffect 渲染，不再自绘渐变/描边/阴影
    .backgroundEffect({
      radius: VisualLevel.glassBlur(),
      saturation: PLAYER_GLASS_SATURATION,
      brightness: PLAYER_GLASS_BRIGHTNESS,
      color: Theme.WHITE_08
    })
    .borderRadius(Theme.MINI_PLAYER_RADIUS)
    .clip(true)
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        PanGesture({ fingers: 1, direction: PanDirection.Left, distance: 24 })
          .onActionUpdate((event: GestureEvent) => {
            this.updateSwipe(event.offsetX);
          })
          .onActionEnd(() => {
            this.finishSwipe();
          })
          .onActionCancel(() => {
            this.settleSwipe();
          }),
        PanGesture({ fingers: 1, direction: PanDirection.Right, distance: 24 })
          .onActionUpdate((event: GestureEvent) => {
            this.updateSwipe(event.offsetX);
          })
          .onActionEnd(() => {
            this.finishSwipe();
          })
          .onActionCancel(() => {
            this.settleSwipe();
          })
      )
    )
    .onClick(() => {
      this.onOpenPlayer();
    })
    .accessibilityCustomActions([
      {
        name: I18n.t('previous_track'),
        onAction: () => {
          this.vm.previousTrack();
        }
      },
      {
        name: I18n.t('next_track'),
        onAction: () => {
          this.vm.next();
        }
      }
    ])
  }
}
