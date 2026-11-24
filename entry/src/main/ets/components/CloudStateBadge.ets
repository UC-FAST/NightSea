import { curves } from '@kit.ArkUI';
import { Theme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { Icon } from '../common/Icons';
import { CloudSyncBadgeState, cloudSyncBadgeIconName } from '../model/CloudSyncBadgeState';

const APPEAR_OVERSHOOT: number = 1.1;
const APPEAR_MS: number = 150;
const SETTLE_MS: number = 100;
const DISAPPEAR_MS: number = 140;
const DISAPPEAR_CURVE: curves.ICurve = curves.cubicBezierCurve(0.4, 0, 1, 1);

@Component
export struct CloudStateBadge {
  @Prop @Watch('onStateChanged') state: number = CloudSyncBadgeState.HIDDEN;
  @Prop badgeSize: number = 18;
  @Prop iconSize: number = 11;
  @Prop left: number = 0;
  @Prop top: number = 0;

  @State private displayState: number = CloudSyncBadgeState.HIDDEN;
  @State private badgeScale: number = 0;
  @State private badgeOpacity: number = 0;
  private disappearing: boolean = false;

  aboutToAppear(): void {
    if (this.state !== CloudSyncBadgeState.HIDDEN) {
      this.displayState = this.state;
      this.badgeScale = 1;
      this.badgeOpacity = 1;
    }
  }

  private onStateChanged(): void {
    if (this.state === CloudSyncBadgeState.HIDDEN) {
      if (this.displayState === CloudSyncBadgeState.HIDDEN) {
        return;
      }
      if (this.badgeScale <= 0 && this.badgeOpacity <= 0) {
        this.displayState = CloudSyncBadgeState.HIDDEN;
        return;
      }
      this.playDisappear();
      return;
    }
    if (this.displayState === CloudSyncBadgeState.HIDDEN || this.badgeScale <= 0) {
      this.displayState = this.state;
      this.playAppear();
      return;
    }
    if (this.displayState !== this.state) {
      this.playDisappear();
    }
  }

  private playAppear(): void {
    this.disappearing = false;
    const keyframes: KeyframeState[] = [
      {
        duration: 0,
        event: () => {
          this.badgeScale = 0;
          this.badgeOpacity = 0;
        }
      },
      {
        duration: APPEAR_MS,
        curve: Theme.EASE,
        event: () => {
          this.badgeScale = APPEAR_OVERSHOOT;
          this.badgeOpacity = 1;
        }
      },
      {
        duration: SETTLE_MS,
        curve: Theme.EASE,
        event: () => {
          this.badgeScale = 1;
          this.badgeOpacity = 1;
        }
      }
    ];
    this.getUIContext().keyframeAnimateTo({}, keyframes);
  }

  private playDisappear(): void {
    if (this.disappearing) {
      return;
    }
    this.disappearing = true;
    const keyframes: KeyframeState[] = [
      {
        duration: DISAPPEAR_MS,
        curve: DISAPPEAR_CURVE,
        event: () => {
          this.badgeScale = 0;
          this.badgeOpacity = 0;
        }
      }
    ];
    const param: KeyframeAnimateParam = {
      onFinish: () => {
        this.disappearing = false;
        this.badgeScale = 0;
        this.badgeOpacity = 0;
        if (this.state === CloudSyncBadgeState.HIDDEN) {
          this.displayState = CloudSyncBadgeState.HIDDEN;
          return;
        }
        this.displayState = this.state;
        this.playAppear();
      }
    };
    this.getUIContext().keyframeAnimateTo(param, keyframes);
  }

  private cloudStateLabel(): string {
    if (this.displayState === CloudSyncBadgeState.UPLOADING) {
      return I18n.t('cloud_sync_uploading');
    }
    if (this.displayState === CloudSyncBadgeState.UPLOADED) {
      return I18n.t('cloud_sync_uploaded');
    }
    if (this.displayState === CloudSyncBadgeState.CLOUD_AND_LOCAL) {
      return I18n.t('cloud_sync_cloud_and_local');
    }
    if (this.displayState === CloudSyncBadgeState.NOT_UPLOADED) {
      return I18n.t('cloud_sync_not_uploaded');
    }
    if (this.displayState === CloudSyncBadgeState.DOWNLOADING) {
      return I18n.t('cloud_sync_downloading');
    }
    if (this.displayState === CloudSyncBadgeState.LOADING) {
      return I18n.t('cloud_sync_syncing');
    }
    return this.displayState === CloudSyncBadgeState.HIDDEN ? '' : I18n.t('cloud_only_a11y');
  }

  build() {
    Row() {
      Icon({
        name: cloudSyncBadgeIconName(this.displayState),
        iconSize: this.iconSize,
        color: Theme.ON_ACCENT,
        strokeWidth: 2
      })
    }
    .width(this.badgeSize)
    .height(this.badgeSize)
    .justifyContent(FlexAlign.Center)
    .borderRadius(this.badgeSize / 2)
    .backgroundColor(Theme.ACCENT)
    .position({ x: this.left, y: this.top })
    .scale({ x: this.badgeScale, y: this.badgeScale })
    .opacity(this.badgeOpacity)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityText(this.cloudStateLabel())
    .accessibilityLevel(this.displayState === CloudSyncBadgeState.HIDDEN ? 'no' : 'auto')
  }
}
