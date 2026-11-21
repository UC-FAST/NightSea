/**
 * 华为账号登录后保存的本地资料。
 * 仅保留展示所需字段，敏感凭证（authorization code / idToken）不落盘。
 */
export class AccountProfile {
  openID: string = '';
  unionID: string = '';
  nickname: string = '';
  avatarUri: string = '';

  isLoggedIn(): boolean {
    return this.openID.length > 0 || this.unionID.length > 0;
  }

  copy(other: AccountProfile): void {
    this.openID = other.openID;
    this.unionID = other.unionID;
    this.nickname = other.nickname;
    this.avatarUri = other.avatarUri;
  }
}
