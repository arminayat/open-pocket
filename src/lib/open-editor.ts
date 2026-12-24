/** Closes the editor somebody is writing in and says whether it did. It asks first when something would be lost. */
type Close = () => Promise<boolean>;
let close: Close | null = null;

export function setOpenEditor(next: Close | null) { close = next; }

/** Before the app goes to another page by itself. */
export async function leaveEditor() {
  if (!close) return true;
  if (!(await close())) return false;
  // The page must not go away under a sheet that is still closing.
  await new Promise(done => setTimeout(done, 600));
  return true;
}
