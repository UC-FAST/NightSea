import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon, playbackSpeedIconName } from '../common/Icons';
import {
  DEFAULT_PLAYBACK_SPEED, PLAYBACK_SPEED_MAX, PLAYBACK_SPEED_MIN, PLAYBACK_SPEED_STEP,
  playbackSpeedLabel, snapPlaybackSpeed
} from '../model/PlaybackSpeed';

const SPEED_ICON_FADE_IN_MS: number = 160;
const SPEED_ICON_ENTER_OPACITY: number = 0.45;
const SPEED_ICON_ENTER_SCALE: number = 0.86;
/** 折叠圆按钮热区直径。 */
const DIAL_BUTTON_SIZE: number = Theme.HIT_SIZE_LARGE;
/** 折叠圆按钮视觉直径，与旁边歌词按钮一致。 */
const DIAL_VISUAL_SIZE: number = Theme.CONTROL_VISUAL_SIZE;
/** 视觉圆与 44vp 热区之间的内缩。 */
const DIAL_VISUAL_INSET: number = (DIAL_BUTTON_SIZE - DIAL_VISUAL_SIZE) / 2;
/** 展开胶囊尺寸：宽度即胶囊直径，圆角取宽的一半。 */
const PILL_WIDTH: number = 52;
const PILL_RADIUS: number = PILL_WIDTH / 2;
const PILL_TOP_PADDING: number = 18;
const PILL_BOTTOM_PADDING: number = 18;
const PILL_CONTENT_GAP: number = 8;
const PILL_SLIDER_WIDTH: number = 40;
const PILL_SLIDER_HEIGHT: number = 150;
const PILL_ICON_SIZE: number = 24;
/** 胶囊与折叠按钮之间的间距，弹层不再覆盖速度图标。 */
const POPUP_GAP: number = 8;
/** 胶囊开合仅做原地淡入淡出，避免默认退出动效缩放/位移导致布局跳动。 */
const POPUP_FADE_MS: number = Theme.D_DISABLED;

/**
 * 倍速竖向滑动条：折叠态为 36vp 模糊圆形背景的倍速按钮（44vp 热区，与旁边歌词按钮一致）；
 * 点击后通过 bindPopup 在按钮上方留间距展开竖向胶囊：顶部显示当前倍速，
 * 中部竖向 Slider（0.5x–2.0x 七档吸附）；胶囊不覆盖折叠按钮，菜单内不重复显示速度图标。
 */
@ComponentV2
export struct PlaybackSpeedDial {
  @Param playbackSpeed: number = DEFAULT_PLAYBACK_SPEED;
  /** 父级控制是否允许展开；变为 false 时自动收起弹层。 */
  @Param active: boolean = true;
  @Event onSpeedChange: (speed: number) => void = () => {
  };

  @Local private expanded: boolean = false;
  @Local private displaySpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Local private selectedSpeed: number = DEFAULT_PLAYBACK_SPEED;
  @Local private iconOpacity: number = 1;
  @Local private iconScale: number = 1;

  aboutToAppear(): void {
    const snapped: number = snapPlaybackSpeed(this.playbackSpeed);
    this.displaySpeed = snapped;
    this.selectedSpeed = snapped;
  }

  @Monitor('playbackSpeed')
  private onPlaybackSpeedChanged(mon?: IMonitor): void {
    const next: number = snapPlaybackSpeed(this.playbackSpeed);
    const changed: boolean = next !== this.displaySpeed;
    this.displaySpeed = next;
    this.selectedSpeed = next;
    if (changed) {
      this.playIconSwitch();
    }
  }

  @Monitor('active')
  private onActiveChanged(mon?: IMonitor): void {
    if (!this.active) {
      this.expanded = false;
    }
  }

  private playIconSwitch(): void {
    this.iconOpacity = SPEED_ICON_ENTER_OPACITY;
    this.iconScale = SPEED_ICON_ENTER_SCALE;
    this.getUIContext().animateTo({
      duration: SPEED_ICON_FADE_IN_MS,
      curve: Theme.EASE
    }, () => {
      this.iconOpacity = 1;
      this.iconScale = 1;
    });
  }

  private toggleExpanded(): void {
    if (!this.active) {
      return;
    }
    if (!this.expanded) {
      const snapped: number = snapPlaybackSpeed(this.playbackSpeed);
      this.displaySpeed = snapped;
      this.selectedSpeed = snapped;
    }
    this.expanded = !this.expanded;
  }

  private handleSliderChange(value: number, mode: SliderChangeMode): void {
    const next: number = snapPlaybackSpeed(value);
    if (next !== this.displaySpeed) {
      this.displaySpeed = next;
      this.playIconSwitch();
    }
    if (mode === SliderChangeMode.Begin) {
      return;
    }
    if (next !== this.selectedSpeed) {
      this.selectedSpeed = next;
      this.onSpeedChange(next);
    }
  }

  @Builder
  SpeedPopup() {
    Column({ space: PILL_CONTENT_GAP }) {
      Text(playbackSpeedLabel(this.displaySpeed))
        .fontSize(Theme.F_SECONDARY)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_1)
        .opacity(this.iconOpacity)
        .scale({ x: this.iconScale, y: this.iconScale })
        .accessibilityLevel('no')

      Slider({
        value: this.displaySpeed,
        min: PLAYBACK_SPEED_MIN,
        max: PLAYBACK_SPEED_MAX,
        step: PLAYBACK_SPEED_STEP,
        style: SliderStyle.InSet,
        direction: Axis.Vertical,
        reverse: true
      })
        .width(PILL_SLIDER_WIDTH)
        .height(PILL_SLIDER_HEIGHT)
        .trackThickness(6)
        .trackColor(Theme.TRACK_UNPLAYED)
        .selectedColor(Theme.ACCENT)
        .blockColor(Theme.ACCENT)
        .blockBorderColor(Theme.CARD_SOLID)
        .blockBorderWidth(2)
        .blockSize({ width: 24, height: 24 })
        .showSteps(true)
        .accessibilityText(I18n.t('playback_speed_slider'))
        .accessibilityDescription(playbackSpeedLabel(this.displaySpeed))
        .onChange((value: number, mode: SliderChangeMode) => {
          this.handleSliderChange(value, mode);
        })
    }
    .width(PILL_WIDTH)
    .padding({ top: PILL_TOP_PADDING, bottom: PILL_BOTTOM_PADDING })
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Stack() {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Icon({
          name: playbackSpeedIconName(this.displaySpeed),
          iconSize: PILL_ICON_SIZE,
          color: Theme.TEXT_2,
          strokeWidth: Theme.ICON_STROKE_THIN
        })
          .opacity(this.iconOpacity)
          .scale({ x: this.iconScale, y: this.iconScale })
      }
      .width(DIAL_VISUAL_SIZE)
      .height(DIAL_VISUAL_SIZE)
      .padding(0)
      .borderRadius(DIAL_VISUAL_SIZE / 2)
      .backgroundColor(Theme.TRANSPARENT)
      .backdropBlur(Theme.CONTROL_BACKDROP_BLUR)
      .responseRegion({
        x: -DIAL_VISUAL_INSET,
        y: -DIAL_VISUAL_INSET,
        width: DIAL_BUTTON_SIZE,
        height: DIAL_BUTTON_SIZE
      })
      .enabled(this.active)
      .accessibilityLevel(this.expanded ? 'no' : 'auto')
      .accessibilityText(I18n.t('playback_speed_a11y', playbackSpeedLabel(this.playbackSpeed)))
      .accessibilityStateDescription(this.expanded ? I18n.t('playback_speed_slider') : '')
      .onClick(() => {
        this.toggleExpanded();
      })
      .bindPopup(this.expanded, {
        builder: this.SpeedPopup,
        placement: Placement.Top,
        enableArrow: false,
        autoCancel: true,
        mask: true,
        popupColor: Theme.CARD_SOLID,
        backgroundBlurStyle: BlurStyle.NONE,
        radius: PILL_RADIUS,
        shadow: ShadowStyle.OUTER_DEFAULT_MD,
        targetSpace: POPUP_GAP,
        focusable: true,
        transition: TransitionEffect.OPACITY.animation({ duration: POPUP_FADE_MS, curve: Theme.EASE }),
        onStateChange: (event: PopupStateChangeParam) => {
          this.expanded = event.isVisible;
        }
      })
    }
    .width(DIAL_BUTTON_SIZE)
    .height(DIAL_BUTTON_SIZE)
    .alignContent(Alignment.Center)
  }
}
