import { Theme } from '../../common/Theme';
import { VisualLevel } from '../../common/VisualLevel';
import { I18n } from '../../common/I18n';
import { Logger } from '../../common/Logger';
import { Song } from '../../model/Song';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { coverSlideState } from '../../viewmodel/CoverSlideState';
import { CoverArt } from '../CoverArt';
import { MiniProgressRing } from './MiniProgressRing';
import { PlayCircle } from '../PlayCircle';
import { TapButton } from '../TapButton';
import { HEADER_ACTION_ICON_SIZE } from '../../common/LayoutConstants';
import {
  COVER_PROGRESS_RING_STROKE, MINI_PLAYER_HORIZONTAL_GAP, MINI_PLAYER_TRAILING_GAP,
  MINI_PLAYER_VERTICAL_PADDING, PLAYER_GLASS_BRIGHTNESS, PLAYER_GLASS_SATURATION
} from '../../common/library/LibraryConstants';
const SWIPE_COMMIT_RATIO: number = 0.39;
const SWIPE_MIN_THRESHOLD: number = 24;
const SWIPE_ANIM_MS: number = 180;
const SWIPE_SETTLE_MS: number = 160;
const TEXT_LINE_GAP: number = 3;
const NEXT_OPTICAL_GAP: number = 1;
const MARQUEE_EPSILON: number = 0.5;
const SWIPE_EPSILON: number = 0.01;
const MINI_PRESS_MS: number = 90;
const MINI_RETURN_MS: number = 150;
const MINI_PRESS_SCALE: number = 0.9;
const MINI_NEXT_NUDGE_VP: number = 4;

@ComponentV2
export struct MiniPlayer {
  @Require @Param vm: PlayerViewModel;
  @Param title: string = '';
  @Param artist: string = '';
  @Param cover: string = '';
  @Param miniCoverHidden: boolean = false;
  @Param currentSongId: string = '';
  @Local private textWidth: number = 0;
  @Local private swipeOffsetX: number = 0;
  private swipeAnimating: boolean = false;
  @Local private playScale: number = 1;
  @Local private nextScale: number = 1;
  @Local private nextShift: number = 0;
  @Local private queueScale: number = 1;
  @Event onOpenPlayer: () => void = () => {};
  @Event onOpenQueue: () => void = () => {};
  @Event onCoverArea: (x: number, y: number, size: number) => void = () => {};

  aboutToAppear(): void {
    const song: Song | undefined = this.vm.currentSong();
    Logger.info('MINI_DEBUG', `mini player appeared song=${song !== undefined ? song.id : ''}`);
  }

  private requestNextTrack(): void {
    coverSlideState.arm(1);
    this.vm.next();
  }

  private requestPreviousTrack(): void {
    coverSlideState.arm(-1);
    this.vm.previousTrack();
  }

  private playDown(): void {
    this.getUIContext().animateTo({
      duration: MINI_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.playScale = MINI_PRESS_SCALE;
    });
  }

  private playUp(): void {
    this.getUIContext().animateTo({
      duration: MINI_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.playScale = 1;
    });
  }

  private nextDown(): void {
    this.getUIContext().animateTo({
      duration: MINI_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.nextScale = MINI_PRESS_SCALE;
      this.nextShift = MINI_NEXT_NUDGE_VP;
    });
  }

  private nextUp(): void {
    this.getUIContext().animateTo({
      duration: MINI_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.nextScale = 1;
      this.nextShift = 0;
    });
  }

  private queueDown(): void {
    this.getUIContext().animateTo({
      duration: MINI_PRESS_MS,
      curve: Theme.EASE
    }, () => {
      this.queueScale = MINI_PRESS_SCALE;
    });
  }

  private queueUp(): void {
    this.getUIContext().animateTo({
      duration: MINI_RETURN_MS,
      curve: Theme.EASE
    }, () => {
      this.queueScale = 1;
    });
  }

  @Monitor('currentSongId')
  onCurrentSongChanged(mon?: IMonitor): void {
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
        this.requestNextTrack();
      } else {
        this.requestPreviousTrack();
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
          this.requestNextTrack();
        } else {
          this.requestPreviousTrack();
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
    return Theme.MINI_COVER + COVER_PROGRESS_RING_STROKE * 2;
  }

  @Builder
  SongInfo(title: string, artist: string, current: boolean) {
    Column({ space: TEXT_LINE_GAP }) {
      if (current) {
        Text(title)
          .width('100%')
          .fontSize(Theme.F_LIST_TITLE)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.MARQUEE })
          .marqueeOptions({
            start: !this.swipeAnimating && Math.abs(this.swipeOffsetX) < MARQUEE_EPSILON,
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
            version: this.vm.coverVersion,
            clearOnPathChange: true,
            slideOnPathChange: true,
            slideDirection: coverSlideState.direction,
            foregroundSyncSeq: this.vm.coverForegroundSyncSeq
          })

          MiniProgressRing({
            vm: this.vm,
            ringSize: this.ringSize(),
            strokeWidth: COVER_PROGRESS_RING_STROKE
          })
        }
        .width(Theme.MINI_COVER)
        .height(Theme.MINI_COVER)
        // 保持封面与文本原有间距。
        .margin({ right: MINI_PLAYER_HORIZONTAL_GAP })
        .opacity(this.miniCoverHidden ? 0 : 1)
        .accessibilityLevel('no')
        .onAreaChange((oldValue: Area, newValue: Area) => {
          this.onCoverArea(
            Number(newValue.globalPosition.x),
            Number(newValue.globalPosition.y),
            Theme.MINI_COVER
          );
        })
        .onClick(() => {
          this.onOpenPlayer();
        })

        Stack({ alignContent: Alignment.TopStart }) {
          if (this.hasTextWidth() && Math.abs(this.swipeOffsetX) > SWIPE_EPSILON) {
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

          Column({ space: TEXT_LINE_GAP }) {
            Text(this.currentTitleForUi())
              .width('100%')
              .fontSize(Theme.F_LIST_TITLE)
              .fontWeight(FontWeight.Medium)
              .fontColor(Theme.TEXT_1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.MARQUEE })
              .marqueeOptions({
                start: !this.swipeAnimating && Math.abs(this.swipeOffsetX) < MARQUEE_EPSILON,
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
          onPressDown: () => {
            this.playDown();
          },
          onPressUp: () => {
            this.playUp();
          },
          onTap: () => {
            this.vm.toggle();
          }
        })
          .scale({ x: this.playScale, y: this.playScale })
          // 36vp 圆圈外有 2vp 热区余量，视觉上仍保持文本到圆圈的 14vp 间距。
          .margin({ left: MINI_PLAYER_HORIZONTAL_GAP })

        TapButton({
          iconName: 'next',
          hitSize: Theme.HIT_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: Theme.ICON_SIZE_DEFAULT,
          color: Theme.TEXT_1,
          accessibilityLabel: I18n.t('next_track'),
          onPressDown: () => {
            this.nextDown();
          },
          onPressUp: () => {
            this.nextUp();
          },
          onTap: () => {
            this.requestNextTrack();
          }
        })
          .scale({ x: this.nextScale, y: this.nextScale })
          .translate({ x: this.nextShift })
          // 圆圈右余量 2 + 图标左余量 8 + 8 = 18vp 视觉净距。
          .margin({ left: MINI_PLAYER_TRAILING_GAP })

        TapButton({
          iconName: 'play-queue',
          hitSize: Theme.HIT_SIZE,
          bg: Theme.TRANSPARENT,
          iconSize: HEADER_ACTION_ICON_SIZE,
          color: Theme.TEXT_1,
          accessibilityLabel: I18n.t('play_queue_title'),
          onPressDown: () => {
            this.queueDown();
          },
          onPressUp: () => {
            this.queueUp();
          },
          onTap: () => {
            this.onOpenQueue();
          }
        })
          .scale({ x: this.queueScale, y: this.queueScale })
          // 下一首图标右余量 8 + 队列图标左余量 9 + 1 = 18vp 视觉净距。
          .margin({ left: NEXT_OPTICAL_GAP })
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
    // 深色用系统背景模糊；浅色用白色胶囊 + 细边框 + 轻阴影。
    .backgroundColor(Theme.isDark ? Color.Transparent : Theme.BG_ELEV)
    .backgroundEffect({
      radius: Theme.isDark ? VisualLevel.glassBlur() : 0,
      saturation: Theme.isDark ? PLAYER_GLASS_SATURATION : 1,
      brightness: PLAYER_GLASS_BRIGHTNESS,
      color: Theme.isDark ? Theme.WHITE_08 : Color.Transparent
    })
    .borderRadius(Theme.MINI_PLAYER_RADIUS)
    .border({
      width: Theme.isDark ? 0 : Theme.HAIRLINE_WIDTH,
      color: Theme.CONTROL_BORDER,
      radius: Theme.MINI_PLAYER_RADIUS
    })
    .clip(true)
    .shadow(Theme.isDark
      ? { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
      : {
        radius: Theme.SHADOW_MINI_RADIUS,
        color: Theme.SHADOW_CARD,
        offsetX: 0,
        offsetY: Theme.SHADOW_OFFSET_Y
      })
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
          this.requestPreviousTrack();
        }
      },
      {
        name: I18n.t('next_track'),
        onAction: () => {
          this.requestNextTrack();
        }
      }
    ])
  }
}
