export class LibraryLoadStatus {
  songsFailed: boolean = false;
  playlistsFailed: boolean = false;
  membershipsFailed: boolean = false;
  playStatsFailed: boolean = false;
  blocklistStatesFailed: boolean = false;
  blocklistIdsFailed: boolean = false;

  hasCoreFailure(): boolean {
    return this.songsFailed || this.playlistsFailed || this.playStatsFailed ||
      this.blocklistStatesFailed || this.blocklistIdsFailed;
  }

  hasAnyFailure(): boolean {
    return this.hasCoreFailure() || this.membershipsFailed;
  }
}
