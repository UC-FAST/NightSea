export function deleteSongMessageKey(single: boolean, hasOwnedAudioCopy: boolean,
  deleteCloud: boolean): string {
  const cloud: string = deleteCloud ? 'cloud' : 'local';
  const owned: string = hasOwnedAudioCopy ? '_owned' : '';
  return single ? `delete_song_message_one_${cloud}${owned}`
    : `delete_song_message_many_${cloud}${owned}`;
}
