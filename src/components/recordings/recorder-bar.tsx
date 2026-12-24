import { useEffect, useState } from 'react';
import { View } from 'react-native';
import { Card, Spinner } from 'heroui-native';
import { Button } from '@/components/button';
import { Icon } from '@/components/icon';
import { PocketDevice } from '@/components/pocket-device';
import { AppText, useLargeText } from '@/components/screen';
import { useReminderOffer } from '@/components/still-recording';
import { usePocket } from '@/contexts/pocket-context';
import { recorderColor } from '@/lib/pocket/protocol';
import { clock, recorderStatus } from '@/lib/pocket/recorder-status';

/** Counts up while the Pocket records. */
function RecordingTime({ since }: { since: number }) {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(timer);
  }, []);
  return <AppText className="text-sm text-muted" style={{ fontVariant: ['tabular-nums'] }}>{clock(now - since)}</AppText>;
}

/** The recorder above the recordings: how it is, and the one thing to do with it. */
export function RecorderBar() {
  const pocket = usePocket();
  useReminderOffer();
  const { recording, progress, device, saved, info, busy, isDisconnected, settings } = pocket;
  const status = recorderStatus({ busy, connected: Boolean(device), isDisconnected, recording, progress, battery: info?.battery ?? null, autoDownload: settings.autoDownload });
  const largeText = useLargeText();
  return (
    <Card>
      <Card.Body className={largeText ? 'gap-4' : 'flex-row items-center gap-4'}>
        <View className={`flex-row items-center gap-4 ${largeText ? '' : 'flex-1'}`}>
          <PocketDevice width={26} connected={status.tone === 'ready' || Boolean(progress)} recording={status.tone === 'recording'} color={recorderColor(saved?.device.name)} />
          <View className="flex-1 gap-0.5">
            <Card.Title accessibilityLiveRegion="polite">{status.title}</Card.Title>
            {recording && status.detail === null ? <RecordingTime since={recording.since!} />
              : Boolean(status.detail) && <AppText className="text-sm text-muted">{status.detail}</AppText>}
          </View>
        </View>
        {status.action === 'start' ? <Button size="sm" variant="secondary" accessibilityLabel="Start recording" onPress={() => void pocket.startRecording()}>
          <Icon name="ellipse" size={12} color="#ef4444" /><Button.Label>Record</Button.Label>
        </Button>
          : status.action === 'stop' ? <Button size="sm" variant="danger" accessibilityLabel="Stop recording" onPress={() => void pocket.stopRecording()}>
            <Icon name="stop" size={14} color="#ffffff" /><Button.Label>Stop</Button.Label>
          </Button>
            : status.action === 'connect' ? <Button size="sm" variant="secondary" onPress={() => void pocket.reconnect()}>Connect</Button>
              : <Spinner size="sm" />}
      </Card.Body>
    </Card>
  );
}
