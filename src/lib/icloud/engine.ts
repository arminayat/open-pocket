import { compareSummaries, type SummaryEntry } from '../ai/state';
import type { LocalRecording } from '../pocket/types';
import { readableText } from '../transcription/lines';
import { recordingKey } from '../transcription/state';
import {
  archivePath, artifactsForMaterial, compareArtifacts, documentFamily, folderName,
  manifestForRecording, ownsFolder, parseArtifact, parseManifest, summaryEntry, timeOfFolder, titleOfFolder,
} from './archive';
import { DEVICE_ID, deviceNoteText, mergeDeviceNotes, noteChanged, parseDeviceNote, type DeviceNote } from './devices';
import type { ICloudFile, ICloudSyncOptions, ICloudSyncResult, RecordingManifest, SummaryArtifact, TextArtifact, Unwritten } from './types';

/** A transcript stays this long after it was replaced, in case two devices edited the same one. */
const KEEP_REPLACED_MS = 24 * 60 * 60 * 1000;
/** A device uploads a recording first and its text right after, so a new arrival without text may still get it. */
const TEXT_ARRIVES_MS = 2 * 60 * 1000;

/**
 * Reconcile immutable documents. Missing cloud entries never imply local deletion; only a device's note does.
 * A recording's identity is the audio checksum in its folder's `recording.json`; folders are readable
 * labels, `YYYY-MM-DD/HH.MM – AI title`, that OpenPocket moves and renames as titles arrive.
 */
export async function syncICloud(options: ICloudSyncOptions): Promise<ICloudSyncResult> {
  const { session, transport, checkActive } = options;
  const result: ICloudSyncResult = { pending: 0, errors: 0, conflicts: 0, published: 0, imported: 0, uploaded: 0 };
  const pending = new Set<string>();
  const files = new Map<string, ICloudFile>();
  const textCache = new Map<string, string>();
  const localBySha = new Map<string, Map<string, LocalRecording>>();
  const blockedFolders = new Set<string>();
  const unpublished = new Set<string>();

  async function active<T>(work: () => Promise<T>): Promise<T> {
    checkActive();
    const value = await work();
    checkActive();
    return value;
  }

  function failed(context: string, cause: unknown): void {
    // An account/consent change must escape rather than be swallowed as a per-file error.
    checkActive();
    result.errors += 1;
    options.onError?.(context, cause);
  }

  async function read(path: string): Promise<string | null> {
    const cached = textCache.get(path);
    if (cached !== undefined) return cached;
    const text = await active(() => transport.readText(session, path));
    if (text === null) pending.add(path);
    else {
      textCache.set(path, text);
      if (files.get(path)?.uploaded) pending.delete(path);
    }
    return text;
  }

  function published(path: string): void {
    files.set(path, { path, downloaded: true, uploaded: false, conflict: false, modified: Date.now() });
    pending.add(path);
    result.published += 1;
  }

  async function putText(path: string, text: string): Promise<void> {
    if (files.has(path)) return;
    await active(() => transport.putText(session, path, text));
    textCache.set(path, text);
    published(path);
  }

  options.onStage?.('Checking iCloud files');
  const scan = await active(() => transport.scan(session));
  result.errors = scan.errors;
  if (scan.errors) options.onError?.('Checking iCloud files', new Error(`${scan.errors} iCloud folder entries could not be read.`));
  // Query gathering is not an empty folder. Wait before deciding anything is absent.
  if (scan.gathering) return { ...result, pending: 1 };
  const devices: Record<string, DeviceNote> = {};
  const unread: string[] = [];
  const inTwoVersions = new Set<string>();
  for (const { id, text } of await active(() => transport.readDevices(session))) {
    if (!DEVICE_ID.test(id)) continue;
    if (text === undefined) { unread.push(id); pending.add(`devices/${id}`); continue; }
    const note = parseDeviceNote(text);
    if (!note) continue;
    if (devices[id]) inTwoVersions.add(id);
    devices[id] = devices[id] ? mergeDeviceNotes(devices[id], note) : note;
  }
  // First of all, so nothing that was deleted elsewhere is sent back to iCloud.
  const deletions = await active(() => options.adoptDevices(devices, unread));
  for (const file of scan.files) {
    if (!archivePath(file.path)) continue;
    const prior = files.get(file.path);
    files.set(file.path, prior ? { ...file, conflict: true } : file);
  }
  for (const file of files.values()) {
    if (file.conflict) result.conflicts += 1;
    if (!file.uploaded || !file.downloaded) pending.add(file.path);
    if (file.uploaded) result.uploaded += 1;
  }

  // Learn which recording each folder holds. A folder whose metadata is not readable yet keeps its name reserved.
  const manifests = new Map<string, RecordingManifest>();
  const foldersBySha = new Map<string, string[]>();
  const folderNames = new Set<string>();
  for (const file of files.values()) {
    const part = archivePath(file.path);
    if (!part) continue;
    folderNames.add(part.folder);
    if (part.leaf !== 'recording.json') continue;
    if (file.conflict) { blockedFolders.add(part.folder); continue; }
    try {
      const raw = await read(file.path);
      if (raw === null) continue;
      const manifest = parseManifest(raw);
      manifests.set(part.folder, manifest);
      foldersBySha.set(manifest.sha256, [...foldersBySha.get(manifest.sha256) ?? [], part.folder].sort());
    } catch (cause) {
      blockedFolders.add(part.folder);
      failed(`Reading ${part.folder}`, cause);
    }
  }
  // Delete what any device deleted, before this run copies or imports anything.
  for (const [folder, manifest] of manifests) {
    const deletion = deletions[manifest.id];
    const audioPath = `${folder}/audio.mp3`;
    if (!deletion || (deletion.keepText && !files.has(audioPath))) continue;
    try {
      await active(() => transport.removeRecording(session, folder, manifest.sha256, deletion.keepText));
      const gone = deletion.keepText ? [audioPath] : [...files.keys()].filter(path => archivePath(path)?.folder === folder);
      for (const path of gone) { files.delete(path); pending.delete(path); }
      if (deletion.keepText) continue;
      manifests.delete(folder);
      folderNames.delete(folder);
      foldersBySha.set(manifest.sha256, foldersBySha.get(manifest.sha256)!.filter(item => item !== folder));
    } catch (cause) {
      blockedFolders.add(folder);
      failed(`Deleting ${folder}`, cause);
    }
  }
  const usableFolders = (sha: string) => (foldersBySha.get(sha) ?? []).filter(folder => !blockedFolders.has(folder));
  /** The readable name for a recording, with a short checksum when another recording already uses it. */
  const targetName = (manifest: RecordingManifest, title?: string, named?: string) => {
    const plain = folderName(manifest, title, false, named);
    const holder = manifests.get(plain);
    return holder && holder.sha256 !== manifest.sha256 ? folderName(manifest, title, true, named) : plain;
  };

  options.onStage?.('Saving recordings and text to the iCloud folder');
  // Complete this phase before adopting cloud text. Both devices' concurrent local revisions survive.
  const plans: { sha: string; manifest: RecordingManifest; summary?: SummaryEntry }[] = [];
  for (const material of options.materials) {
    const { recording } = material;
    // Deleted meanwhile; what stays of it is looked at in the next run.
    if (deletions[recording.id] && !(deletions[recording.id].keepText && recording.textOnly)) continue;
    let localFolder: string | undefined;
    try {
      checkActive();
      const key = recordingKey(recording);
      // Validate inexpensive metadata before hashing a potentially large local file.
      manifestForRecording(recording, '0'.repeat(64));
      const sha = recording.textOnly ?? options.audioHashes.get(key)
        ?? await active(() => transport.identify(recording.uri, recording.bytes));
      const manifest = manifestForRecording(recording, sha);
      options.audioHashes.set(key, sha);
      const known = foldersBySha.get(sha) ?? [];
      const usable = usableFolders(sha);
      if (known.length && !usable.length) continue;
      // Publish into the folder that already holds this recording, whatever it is called; else a new readable one.
      const preferred = targetName(manifest, material.summary?.title);
      const folder = usable.includes(preferred) ? preferred : usable[0] ?? preferred;
      localFolder = folder;
      const manifestPath = `${folder}/recording.json`;
      const audioPath = `${folder}/audio.mp3`;
      if (files.get(manifestPath)?.conflict || files.get(audioPath)?.conflict) {
        blockedFolders.add(folder);
        continue;
      }
      const remote = manifests.get(folder);
      // Its metadata exists but is not readable yet; wait rather than publish into an unknown recording's folder.
      if (!remote && files.has(manifestPath)) continue;
      if (remote && JSON.stringify(remote) !== JSON.stringify(manifest)) {
        blockedFolders.add(folder);
        throw new Error('Conflicting iCloud recording metadata.');
      }
      // Publish audio first; a partial run without a manifest is safe to complete later.
      if (!files.has(audioPath) && !recording.textOnly) {
        await active(() => transport.putAudio(session, folder, recording.uri, recording.bytes, sha));
        published(audioPath);
      }
      await putText(manifestPath, JSON.stringify(manifest));
      if (!remote) {
        manifests.set(folder, manifest);
        folderNames.add(folder);
        foldersBySha.set(sha, [...known, folder].sort());
      }
      const copies = localBySha.get(sha) ?? new Map<string, LocalRecording>();
      copies.set(key, recording);
      localBySha.set(sha, copies);
      plans.push({ sha, manifest, summary: material.summary });
      const artifacts = artifactsForMaterial(material);
      const withTimes = artifacts.some(artifact => artifact.kind === 'lines');
      for (const artifact of artifacts) {
        const family = documentFamily(artifact.kind);
        try {
          const text = JSON.stringify(artifact);
          const digest = await active(() => options.sha256(text));
          const leaf = `${artifact.kind}-${digest}.json`;
          parseArtifact(text, leaf, digest);
          const path = `${folder}/${leaf}`;
          if (files.get(path)?.conflict) {
            unpublished.add(`${sha}/${family}`);
            continue;
          }
          if (files.has(path)) {
            const existing = await read(path);
            if (existing === null) {
              unpublished.add(`${sha}/${family}`);
              continue;
            }
            // A filename alone is not evidence our revision is safely archived.
            parseArtifact(existing, leaf, await active(() => options.sha256(existing)));
          }
          await putText(path, text);
          // One readable copy for Files and Finder; the JSON document is what OpenPocket imports.
          if (artifact.kind === 'transcript' && withTimes) continue;
          await putText(`${folder}/${artifact.kind}-${digest}.${family === 'transcript' ? 'txt' : 'md'}`,
            artifact.kind === 'summary' ? `# ${artifact.title}\n\n${artifact.text}\n`
              : artifact.kind === 'lines' ? readableText(artifact, true) : artifact.text);
        } catch (cause) {
          // Do not replace a local revision whose archive could not be published.
          unpublished.add(`${sha}/${family}`);
          failed(`Saving ${artifact.kind} for ${recording.id}`, cause);
        }
      }
    } catch (cause) {
      if (localFolder) blockedFolders.add(localFolder);
      failed(`Saving recording ${recording.id}`, cause);
    }
  }

  options.onStage?.('Reading recordings and text from iCloud');
  const latestSummary = new Map<string, SummaryArtifact>();
  const replaced: { path: string; since: string; by: string }[] = [];
  const unwritten: Unwritten = { transcripts: [], summaries: [] };
  const documents = new Map<string, { file: ICloudFile; leaf: string; kind: TextArtifact['kind'] }[]>();
  for (const file of files.values()) {
    const part = archivePath(file.path);
    const kind = part && /^(transcript|lines|note|summary)-[a-f0-9]{64}\.json$/.exec(part.leaf)?.[1] as TextArtifact['kind'] | undefined;
    if (part && kind) documents.set(part.folder, [...documents.get(part.folder) ?? [], { file, leaf: part.leaf, kind }]);
  }
  for (const sha of foldersBySha.keys()) {
    const folders = usableFolders(sha);
    if (!folders.length) continue;
    const manifest = manifests.get(folders[0])!;
    try {
      let copies = localBySha.get(sha);
      if (!copies) {
        const textOnly = Boolean(deletions[manifest.id]?.keepText);
        const audioFolder = folders.find(folder => files.has(`${folder}/audio.mp3`) && !files.get(`${folder}/audio.mp3`)!.conflict);
        if (!audioFolder && !textOnly) {
          for (const folder of folders) if (!files.has(`${folder}/audio.mp3`)) pending.add(`${folder}/audio.mp3`);
          continue;
        }
        const audioPath = `${audioFolder}/audio.mp3`;
        const uri = textOnly ? null : await active(() => transport.downloadAudio(session, audioPath, manifest.bytes, manifest.sha256));
        if (uri === null && !textOnly) {
          pending.add(audioPath);
          continue;
        }
        const recording = await active(() => options.importRecording(manifest, uri));
        options.audioHashes.set(recordingKey(recording), manifest.sha256);
        copies = new Map([[recordingKey(recording), recording]]);
        localBySha.set(sha, copies);
        result.imported += 1;
      }

      // Text documents from every folder holding this recording, so duplicates still contribute.
      const latest = new Map<ReturnType<typeof documentFamily>, { artifact: TextArtifact; path: string }>();
      const older: { artifact: TextArtifact; path: string }[] = [];
      const found = folders.flatMap(folder => documents.get(folder) ?? []);
      for (const { file, leaf } of found) {
        if (file.conflict || options.settled?.has(leaf)) continue;
        try {
          const raw = await read(file.path);
          if (raw === null) continue;
          const digest = await active(() => options.sha256(raw));
          const artifact = parseArtifact(raw, leaf, digest);
          const family = documentFamily(artifact.kind);
          const current = latest.get(family);
          const document = { artifact, path: file.path };
          if (!current || compareArtifacts(artifact, current.artifact) > 0) {
            if (current) older.push(current);
            latest.set(family, document);
          } else older.push(document);
        } catch (cause) { failed(`Reading ${leaf}`, cause); }
      }
      for (const { artifact, path } of older) {
        const newest = latest.get(documentFamily(artifact.kind))!;
        if (newest.artifact.updatedAt === artifact.updatedAt) continue;
        options.settled?.add(archivePath(path)!.leaf);
        if (documentFamily(artifact.kind) === 'transcript') replaced.push({ path, since: newest.artifact.updatedAt, by: newest.path });
      }
      // A document that can't be read yet counts as written: names are known long before contents.
      const isWritten = (family: ReturnType<typeof documentFamily>) => found.some(item => documentFamily(item.kind) === family);
      if (folders.length === foldersBySha.get(sha)!.length) for (const recording of copies.values()) {
        if (recording.transport !== 'icloud' || Date.now() - Date.parse(recording.downloadedAt) < TEXT_ARRIVES_MS) continue;
        if (!isWritten('transcript')) unwritten.transcripts.push(recordingKey(recording));
        if (!isWritten('summary')) unwritten.summaries.push(recordingKey(recording));
      }
      for (const [family, { artifact }] of latest) {
        if (artifact.kind === 'summary') latestSummary.set(sha, artifact);
        if (unpublished.has(`${sha}/${family}`)) continue;
        for (const recording of copies.values()) {
          try {
            if (artifact.kind === 'transcript' || artifact.kind === 'lines') await active(() => options.mergeTranscript(recording, artifact));
            else if (artifact.kind === 'summary') await active(() => options.mergeSummary(recording, artifact));
            else await active(() => options.mergeNote(recording, artifact));
          } catch (cause) { failed(`Merging ${artifact.kind} for ${recording.id}`, cause); }
        }
      }
    } catch (cause) { failed(`Importing ${folders[0]}`, cause); }
  }
  // A device whose note isn't here yet may be the one that writes them.
  if (!scan.errors && !unread.length) options.onUnwritten?.(unwritten);

  // Last, so this run's paths stayed valid: merge duplicate folders and give each its readable name.
  options.onStage?.('Naming recording folders');
  for (const plan of plans) {
    const folders = usableFolders(plan.sha);
    // A folder someone renamed in Files or Finder keeps its name, and its duplicates are left alone too.
    if (!folders.length || folders.some(folder => !ownsFolder(folder, plan.manifest))) continue;
    // The newest summary on either side, so devices agree on the title instead of renaming back and forth;
    // without one, keep the title a folder already has, so a title is never taken away.
    const cloud = latestSummary.get(plan.sha);
    const newest = cloud && (!plan.summary || compareSummaries(summaryEntry('', cloud), plan.summary) > 0)
      ? cloud.title : plan.summary?.title;
    const title = newest ?? folders.map(folder => titleOfFolder(folder, plan.manifest)).find(Boolean);
    const target = targetName(plan.manifest, title, folders.map(folder => timeOfFolder(folder, plan.manifest)).find(Boolean));
    try {
      const keep = folders.includes(target) ? target : folders[0];
      for (const other of folders) {
        if (other !== keep) await active(() => transport.moveFolder(session, other, keep, plan.sha));
      }
      if (keep !== target && !folderNames.has(target)) {
        await active(() => transport.moveFolder(session, keep, target, plan.sha));
      }
    } catch (cause) { failed(`Naming ${folders[0]}`, cause); }
  }
  // Earlier versions of an edited transcript, once the newest one is safe in iCloud. The day counts from when both files
  // were there: a first transcript carries the start of its recording, however late it was written.
  for (const { path, since, by } of replaced) {
    const newer = files.get(by);
    const replacedAt = Math.max(Date.parse(since), newer?.modified ?? Date.now(), files.get(path)?.modified ?? 0);
    if (!newer?.uploaded || Date.now() - replacedAt < KEEP_REPLACED_MS) continue;
    for (const name of [path, path.replace(/\.json$/, '.txt')]) {
      if (!files.has(name)) continue;
      // The folder may have been renamed a moment ago; the next run finds it under its new name.
      try { await active(() => transport.removeText(session, name)); } catch { checkActive(); }
    }
  }
  // After a reinstall this device's own note knows more than the device does, so it is read before it is replaced.
  if (options.device && !unread.includes(options.device.id)) {
    const { id, note } = options.device;
    const next = note();
    if (inTwoVersions.has(id) || noteChanged(next, devices[id])) {
      try { await active(() => transport.writeDevice(session, id, deviceNoteText(next))); }
      catch (cause) { failed('Telling other devices', cause); }
    }
  }
  checkActive();
  return { ...result, pending: pending.size };
}
