export enum PlayModeType {
  SEQUENCE = 0,
  SINGLE = 1,
  LIST = 2,
  SHUFFLE = 3
}

export function playModeKey(mode: PlayModeType): string {
  if (mode === PlayModeType.SEQUENCE) {
    return 'mode_sequence';
  }
  if (mode === PlayModeType.SINGLE) {
    return 'mode_single';
  }
  if (mode === PlayModeType.SHUFFLE) {
    return 'mode_shuffle';
  }
  return 'mode_list';
}

export function playModeIcon(mode: PlayModeType): string {
  if (mode === PlayModeType.SEQUENCE) {
    return 'mode-sequence';
  }
  if (mode === PlayModeType.SINGLE) {
    return 'mode-single';
  }
  if (mode === PlayModeType.SHUFFLE) {
    return 'mode-shuffle';
  }
  return 'mode-list';
}

export function nextPlayMode(mode: PlayModeType): PlayModeType {
  if (mode === PlayModeType.SEQUENCE) {
    return PlayModeType.SINGLE;
  }
  if (mode === PlayModeType.SINGLE) {
    return PlayModeType.LIST;
  }
  if (mode === PlayModeType.LIST) {
    return PlayModeType.SHUFFLE;
  }
  return PlayModeType.SEQUENCE;
}

export function modeFromNumber(value: number): PlayModeType {
  if (value === 0) {
    return PlayModeType.SEQUENCE;
  }
  if (value === 1) {
    return PlayModeType.SINGLE;
  }
  if (value === 3) {
    return PlayModeType.SHUFFLE;
  }
  return PlayModeType.LIST;
}
