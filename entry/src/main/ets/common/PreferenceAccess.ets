export interface PreferenceAccess {
  getNumber(key: string, defValue: number): number;
  putNumber(key: string, value: number): void;
}

let preferenceAccess: PreferenceAccess | undefined = undefined;

export function setPreferenceAccess(access: PreferenceAccess): void {
  preferenceAccess = access;
}

export function getPreferenceAccess(): PreferenceAccess | undefined {
  return preferenceAccess;
}
