import { Theme } from '../../common/Theme';
import { VisualLevel } from '../../common/VisualLevel';
import { I18n } from '../../common/I18n';
import { PlayerViewModel } from '../../viewmodel/PlayerViewModel';
import { CoverArt } from '../CoverArt';
import { PlayCircle } from '../PlayCircle';
import { TapButton } from '../TapButton';
import {
  MINI_PLAYER_HORIZONTAL_GAP, MINI_PLAYER_LIFT, MINI_PLAYER_TRAILING_GAP, MINI_PLAYER_VERTICAL_PADDING,
  PLAYER_GLASS_BRIGHTNESS, PLAYER_GLASS_SATURATION
} from '../../pages/index/LibraryConstants';

const MINI_RING_OUTSET: number = 2;

@Component
export struct MiniPlayer {
  @ObjectLink vm: PlayerViewModel;
  @Prop title: string = '';
  @Prop artist: string = '';
  @Prop cover: string = '';
  @Prop miniCoverHidden: boolean = false;
  onOpenPlayer: () => void = () => {};
  onOpenQueue: () => void = () => {};
  onCoverArea: (x: number, y: number, size: number) => void = () => {};

  private ringSize(): number {
    return Theme.MINI_COVER + MINI_RING_OUTSET * 2;
  }

  build() {
    Column() {
      Row() {
        Stack() {
          CoverArt({
            path: this.cover,
            dimension: Theme.MINI_COVER,
            radius: Theme.MINI_COVER_RADIUS,
            showBorder: false,
            contentScale: 1.08,
            version: this.vm.coverVersion,
            clearOnPathChange: true,
            fadeOnPathChange: true
          })

          Progress({
            value: this.vm.positionMs,
            total: this.vm.durationMs > 0 ? this.vm.durationMs : 1,
            type: ProgressType.Ring
          })
            .width(this.ringSize())
            .height(this.ringSize())
            .color(Theme.ACCENT)
            .backgroundColor(Theme.TRACK_UNPLAYED)
            .style({ strokeWidth: 2, enableSmoothEffect: true })
            .hitTestBehavior(HitTestMode.None)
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

        Column({ space: 3 }) {
          Text(this.title)
            .width('100%')
            .fontSize(Theme.F_LIST_TITLE)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.TEXT_1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.MARQUEE })
            .marqueeOptions({ start: true, fadeout: true })
          Text(this.artist)
            .width('100%')
            .fontSize(Theme.F_SECONDARY)
            .fontColor(Theme.TEXT_2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .accessibilityGroup(true)
        .accessibilityDescription(I18n.t('open_player_a11y'))
        .onClick(() => {
          this.onOpenPlayer();
        })

        PlayCircle({
          diameter: 36,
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
          .onActionEnd(() => {
            this.vm.next();
          }),
        PanGesture({ fingers: 1, direction: PanDirection.Right, distance: 24 })
          .onActionEnd(() => {
            this.vm.previousTrack();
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
