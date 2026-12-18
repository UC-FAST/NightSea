import { describe, expect, it } from '@ohos/hypium';
import {
  decideOnInterruptHint,
  decideOnPlayerPaused,
  InterruptAction,
  InterruptDecision,
  InterruptHintKind,
  InterruptWaitPhase
} from '../main/ets/service/audio/AudioInterruptRules';

export default function audioInterruptRulesTest() {
  describe('audio_interrupt_rules', () => {
    it('pause_then_resume_keeps_background_task_until_resumed', 0, () => {
      const pause: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.NONE, InterruptHintKind.PAUSE, 'playing', true);
      expect(pause.phase).assertEqual(InterruptWaitPhase.AWAIT_RESUME);
      expect(pause.action).assertEqual(InterruptAction.PAUSE);
      expect(pause.keepBackgroundTask).assertTrue();

      const paused: InterruptDecision = decideOnPlayerPaused(pause.phase);
      expect(paused.phase).assertEqual(InterruptWaitPhase.AWAIT_RESUME);
      expect(paused.action).assertEqual(InterruptAction.NONE);
      expect(paused.keepBackgroundTask).assertTrue();

      const resume: InterruptDecision = decideOnInterruptHint(
        paused.phase, InterruptHintKind.RESUME, 'paused', true);
      expect(resume.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(resume.action).assertEqual(InterruptAction.RESUME);
      expect(resume.keepBackgroundTask).assertTrue();

      const afterResume: InterruptDecision = decideOnPlayerPaused(resume.phase);
      expect(afterResume.action).assertEqual(InterruptAction.NONE);
      expect(afterResume.keepBackgroundTask).assertFalse();
    });

    it('resume_before_pause_settles_resumes_on_paused_state', 0, () => {
      const pause: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.NONE, InterruptHintKind.PAUSE, 'playing', true);
      const earlyResume: InterruptDecision = decideOnInterruptHint(
        pause.phase, InterruptHintKind.RESUME, 'playing', true);
      expect(earlyResume.phase).assertEqual(InterruptWaitPhase.RESUME_PENDING);
      expect(earlyResume.action).assertEqual(InterruptAction.NONE);
      expect(earlyResume.keepBackgroundTask).assertTrue();

      const paused: InterruptDecision = decideOnPlayerPaused(earlyResume.phase);
      expect(paused.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(paused.action).assertEqual(InterruptAction.RESUME);
      expect(paused.keepBackgroundTask).assertTrue();
    });

    it('stop_hint_cancels_pending_resume', 0, () => {
      const pause: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.NONE, InterruptHintKind.PAUSE, 'playing', true);
      const stop: InterruptDecision = decideOnInterruptHint(
        pause.phase, InterruptHintKind.STOP, 'playing', true);
      expect(stop.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(stop.action).assertEqual(InterruptAction.PAUSE);
      expect(stop.keepBackgroundTask).assertFalse();
      const resume: InterruptDecision = decideOnInterruptHint(
        stop.phase, InterruptHintKind.RESUME, 'paused', true);
      expect(resume.action).assertEqual(InterruptAction.NONE);
      expect(resume.keepBackgroundTask).assertFalse();
    });

    it('user_pause_does_not_keep_background_task_or_resume', 0, () => {
      const paused: InterruptDecision = decideOnPlayerPaused(InterruptWaitPhase.NONE);
      expect(paused.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(paused.action).assertEqual(InterruptAction.NONE);
      expect(paused.keepBackgroundTask).assertFalse();
      const resume: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.NONE, InterruptHintKind.RESUME, 'paused', true);
      expect(resume.action).assertEqual(InterruptAction.NONE);
      expect(resume.keepBackgroundTask).assertFalse();
      const secondPause: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.NONE, InterruptHintKind.PAUSE, 'paused', true);
      expect(secondPause.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(secondPause.action).assertEqual(InterruptAction.NONE);
      expect(secondPause.keepBackgroundTask).assertFalse();
    });

    it('new_pause_after_early_resume_waits_for_resume_again', 0, () => {
      const pending: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.AWAIT_RESUME, InterruptHintKind.RESUME, 'playing', true);
      expect(pending.phase).assertEqual(InterruptWaitPhase.RESUME_PENDING);
      const repause: InterruptDecision = decideOnInterruptHint(
        pending.phase, InterruptHintKind.PAUSE, 'paused', true);
      expect(repause.phase).assertEqual(InterruptWaitPhase.AWAIT_RESUME);
      expect(repause.action).assertEqual(InterruptAction.NONE);
      expect(repause.keepBackgroundTask).assertTrue();
      const paused: InterruptDecision = decideOnPlayerPaused(repause.phase);
      expect(paused.action).assertEqual(InterruptAction.NONE);
      expect(paused.keepBackgroundTask).assertTrue();
    });

    it('resume_in_non_paused_state_clears_wait_without_playback', 0, () => {
      const prepared: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.AWAIT_RESUME, InterruptHintKind.RESUME, 'prepared', true);
      expect(prepared.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(prepared.action).assertEqual(InterruptAction.NONE);
      expect(prepared.keepBackgroundTask).assertFalse();
      const completed: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.AWAIT_RESUME, InterruptHintKind.RESUME, 'completed', true);
      expect(completed.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(completed.action).assertEqual(InterruptAction.NONE);
    });

    it('duck_hints_keep_current_phase', 0, () => {
      const duck: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.AWAIT_RESUME, InterruptHintKind.OTHER, 'paused', true);
      expect(duck.phase).assertEqual(InterruptWaitPhase.AWAIT_RESUME);
      expect(duck.action).assertEqual(InterruptAction.NONE);
      expect(duck.keepBackgroundTask).assertTrue();
      const duckIdle: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.NONE, InterruptHintKind.OTHER, 'playing', true);
      expect(duckIdle.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(duckIdle.keepBackgroundTask).assertFalse();
    });

    it('background_without_mix_pauses_without_auto_resume', 0, () => {
      const pause: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.NONE, InterruptHintKind.PAUSE, 'playing', false);
      expect(pause.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(pause.action).assertEqual(InterruptAction.PAUSE);
      expect(pause.keepBackgroundTask).assertFalse();

      const paused: InterruptDecision = decideOnPlayerPaused(pause.phase);
      expect(paused.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(paused.action).assertEqual(InterruptAction.NONE);
      expect(paused.keepBackgroundTask).assertFalse();

      const resumeFromPaused: InterruptDecision = decideOnInterruptHint(
        pause.phase, InterruptHintKind.RESUME, 'paused', false);
      expect(resumeFromPaused.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(resumeFromPaused.action).assertEqual(InterruptAction.NONE);
      expect(resumeFromPaused.keepBackgroundTask).assertFalse();

      const earlyResume: InterruptDecision = decideOnInterruptHint(
        pause.phase, InterruptHintKind.RESUME, 'playing', false);
      expect(earlyResume.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(earlyResume.action).assertEqual(InterruptAction.NONE);
      expect(earlyResume.keepBackgroundTask).assertFalse();
    });

    it('disallowed_auto_resume_clears_pending_wait', 0, () => {
      const pendingPause: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.AWAIT_RESUME, InterruptHintKind.PAUSE, 'paused', false);
      expect(pendingPause.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(pendingPause.action).assertEqual(InterruptAction.NONE);
      expect(pendingPause.keepBackgroundTask).assertFalse();

      const pendingResume: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.AWAIT_RESUME, InterruptHintKind.RESUME, 'paused', false);
      expect(pendingResume.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(pendingResume.action).assertEqual(InterruptAction.NONE);
      expect(pendingResume.keepBackgroundTask).assertFalse();

      const pendingOther: InterruptDecision = decideOnInterruptHint(
        InterruptWaitPhase.AWAIT_RESUME, InterruptHintKind.OTHER, 'paused', false);
      expect(pendingOther.phase).assertEqual(InterruptWaitPhase.NONE);
      expect(pendingOther.action).assertEqual(InterruptAction.NONE);
      expect(pendingOther.keepBackgroundTask).assertFalse();
    });
  });
}
