export interface LoudnessNativeResult {
  ok: boolean;
  errorCode: number;
  lufs: number;
  peak: number;
  sampleRate: number;
  channels: number;
  durationMs: number;
  scanMs: number;
  blockCount: number;
}

export function analyzeFile(path: string, timeoutMs: number): Promise<LoudnessNativeResult>;
