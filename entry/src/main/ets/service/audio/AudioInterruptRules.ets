/**
 * 系统音频焦点打断（audioInterrupt）后的续播等待状态机，纯函数便于单测。
 *
 * allowAutoResume 为 false（关闭“同时播放”且应用在后台）时，系统打断按普通暂停处理：
 * 不进入等待续播阶段、不保留长时任务，后续 RESUME hint 一律忽略。
 *
 * phase 语义：
 * - NONE：无待续播等待；普通暂停会停止 AUDIO_PLAYBACK 长时任务。
 * - AWAIT_RESUME：已被系统 PAUSE 打断，等待焦点恢复的 RESUME hint；期间保留长时任务，
 *   避免应用在后台失去连续任务被冻结而收不到 RESUME。
 * - RESUME_PENDING：RESUME 已到达但 AVPlayer 尚未进入 paused（暂停尚未落地）；
 *   等 paused 回调后立即续播，期间同样不停长时任务。
 */

export enum InterruptWaitPhase {
  NONE = 0,
  AWAIT_RESUME = 1,
  RESUME_PENDING = 2
}

export enum InterruptHintKind {
  PAUSE = 0,
  STOP = 1,
  RESUME = 2,
  OTHER = 3
}

export enum InterruptAction {
  NONE = 0,
  PAUSE = 1,
  RESUME = 2
}

export interface InterruptDecision {
  phase: InterruptWaitPhase;
  action: InterruptAction;
  /** 本次决策后是否继续保留 AUDIO_PLAYBACK 长时任务（等待续播期间为 true）。 */
  keepBackgroundTask: boolean;
}

/** 处理系统音频打断 hint：返回新的等待阶段、需要执行的播放器动作以及是否保留长时任务。 */
export function decideOnInterruptHint(phase: InterruptWaitPhase, hint: InterruptHintKind,
  playerState: string, allowAutoResume: boolean): InterruptDecision {
  if (!allowAutoResume) {
    if (playerState === 'playing' &&
      (hint === InterruptHintKind.PAUSE || hint === InterruptHintKind.STOP)) {
      return { phase: InterruptWaitPhase.NONE, action: InterruptAction.PAUSE, keepBackgroundTask: false };
    }
    return { phase: InterruptWaitPhase.NONE, action: InterruptAction.NONE, keepBackgroundTask: false };
  }
  if (hint === InterruptHintKind.PAUSE) {
    if (playerState === 'playing') {
      return {
        phase: InterruptWaitPhase.AWAIT_RESUME,
        action: InterruptAction.PAUSE,
        keepBackgroundTask: true
      };
    }
    if (phase !== InterruptWaitPhase.NONE) {
      return {
        phase: InterruptWaitPhase.AWAIT_RESUME,
        action: InterruptAction.NONE,
        keepBackgroundTask: true
      };
    }
    return { phase: InterruptWaitPhase.NONE, action: InterruptAction.NONE, keepBackgroundTask: false };
  }
  if (hint === InterruptHintKind.STOP) {
    return {
      phase: InterruptWaitPhase.NONE,
      action: playerState === 'playing' ? InterruptAction.PAUSE : InterruptAction.NONE,
      keepBackgroundTask: false
    };
  }
  if (hint === InterruptHintKind.RESUME) {
    if (phase === InterruptWaitPhase.NONE) {
      return { phase: InterruptWaitPhase.NONE, action: InterruptAction.NONE, keepBackgroundTask: false };
    }
    if (playerState === 'paused') {
      return { phase: InterruptWaitPhase.NONE, action: InterruptAction.RESUME, keepBackgroundTask: true };
    }
    if (playerState === 'playing') {
      // 暂停尚未落地：等 stateChange('paused') 再续播，避免被后续暂停覆盖。
      return { phase: InterruptWaitPhase.RESUME_PENDING, action: InterruptAction.NONE, keepBackgroundTask: true };
    }
    return { phase: InterruptWaitPhase.NONE, action: InterruptAction.NONE, keepBackgroundTask: false };
  }
  return {
    phase,
    action: InterruptAction.NONE,
    keepBackgroundTask: phase !== InterruptWaitPhase.NONE
  };
}

/** AVPlayer 进入 paused 状态时的决策：打断等待期间保留长时任务，RESUME_PENDING 则立即续播。 */
export function decideOnPlayerPaused(phase: InterruptWaitPhase): InterruptDecision {
  if (phase === InterruptWaitPhase.RESUME_PENDING) {
    return {
      phase: InterruptWaitPhase.NONE,
      action: InterruptAction.RESUME,
      keepBackgroundTask: true
    };
  }
  if (phase === InterruptWaitPhase.AWAIT_RESUME) {
    return {
      phase: InterruptWaitPhase.AWAIT_RESUME,
      action: InterruptAction.NONE,
      keepBackgroundTask: true
    };
  }
  return { phase: InterruptWaitPhase.NONE, action: InterruptAction.NONE, keepBackgroundTask: false };
}
