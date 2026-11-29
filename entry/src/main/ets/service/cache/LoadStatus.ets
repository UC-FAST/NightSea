export class LibraryLoadStatus {
  songsFailed: boolean = false;
  playlistsFailed: boolean = false;
  membershipsFailed: boolean = false;
  playStatsFailed: boolean = false;
  blockedStatesFailed: boolean = false;
  blockedIdsFailed: boolean = false;

  hasCoreFailure(): boolean {
    return this.songsFailed || this.playlistsFailed || this.playStatsFailed ||
      this.blockedStatesFailed || this.blockedIdsFailed;
  }

  hasAnyFailure(): boolean {
    return this.hasCoreFailure() || this.membershipsFailed;
  }
}
