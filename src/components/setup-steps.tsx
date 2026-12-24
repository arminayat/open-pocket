import { useEffect, useEffectEvent, useRef, useState } from 'react';
import { View } from 'react-native';
import { Card, Input, Label, Spinner, TextField, useThemeColor } from 'heroui-native';
import { Button } from '@/components/button';
import { Icon } from './icon';
import { usePocket } from '@/contexts/pocket-context';
import { PocketDevice } from '@/components/pocket-device';
import { AppText } from '@/components/screen';
import { recorderColor } from '@/lib/pocket/protocol';

type StepState = 'done' | 'current' | 'upcoming';

function StepCard({ number, title, summary, state, last, children }: {
  number: number; title: string; summary: string; state: StepState; last?: boolean; children?: React.ReactNode;
}) {
  const onSuccess = useThemeColor('success-foreground');
  const label = state === 'done' ? 'completed' : state === 'current' ? 'current step' : 'not started';
  return (
    <View className="flex-row gap-3">
      <View className="items-center">
        <View accessibilityLabel={`Step ${number}, ${label}`}
          className={`h-8 w-8 items-center justify-center rounded-full ${state === 'done' ? 'bg-success' : state === 'current' ? 'bg-foreground' : 'border border-separator'}`}>
          {state === 'done' ? <Icon name="checkmark" size={18} color={onSuccess} />
            : <AppText className={`text-sm ${state === 'current' ? 'text-background' : 'text-muted'}`} style={{ fontFamily: 'Inter_600SemiBold' }} maxFontSizeMultiplier={1.4}>{number}</AppText>}
        </View>
        {!last && <View className={`mt-1 w-0.5 flex-1 ${state === 'done' ? 'bg-success' : 'bg-separator'}`} />}
      </View>
      <Card className={`mb-4 flex-1 ${state === 'upcoming' ? 'opacity-60' : ''}`}>
        <Card.Body className="gap-3">
          <View className="gap-1">
            <Card.Title>{title}</Card.Title>
            <Card.Description>{summary}</Card.Description>
          </View>
          {state !== 'upcoming' && children}
        </Card.Body>
      </Card>
    </View>
  );
}

/** What is going on, in the step it belongs to. */
function Working({ children }: { children: string }) {
  return (
    <View className="flex-row items-center gap-3" accessibilityLiveRegion="polite" accessibilityState={{ busy: true }}>
      <Spinner size="sm" /><AppText className="flex-1 text-sm text-muted">{children}</AppText>
    </View>
  );
}

/** For people whose sign-in doesn't work, or who already have a key. */
function OwnKey({ disabled }: { disabled: boolean }) {
  const pocket = usePocket();
  const [mode, setMode] = useState<'api-key' | 'device-key'>('api-key');
  const [input, setInput] = useState('');
  const isApiKey = mode === 'api-key';
  const use = () => {
    setInput('');
    void (isApiKey ? pocket.importApiKey(input) : pocket.importDeviceKey(input));
  };
  return (
    <View className="gap-3">
      <View className="flex-row gap-2">
        <Button size="sm" variant={isApiKey ? 'secondary' : 'ghost'} onPress={() => { setMode('api-key'); setInput(''); }}>Personal API key</Button>
        <Button size="sm" variant={isApiKey ? 'ghost' : 'secondary'} onPress={() => { setMode('device-key'); setInput(''); }}>Device key</Button>
      </View>
      <TextField>
        <Label>{isApiKey ? 'Pocket personal API key' : 'Your Pocket’s key, 16 characters'}</Label>
        <Input value={input} onChangeText={setInput} autoCapitalize="none" autoCorrect={false} secureTextEntry textContentType="none" placeholder={isApiKey ? 'pk_…' : 'Enter device key'} />
      </TextField>
      <AppText className="text-xs leading-5 text-muted">{isApiKey ? 'In the official Pocket app, it’s in Settings → Developer → API Keys.' : 'For example from Open Pocket on another iPhone, in Settings → Open Pocket for Mac.'}</AppText>
      <Button variant="secondary" isDisabled={disabled || !input} onPress={use}>Use this key</Button>
    </View>
  );
}

function AccountStep({ state }: { state: StepState }) {
  const { busy, credential, signIn, forget } = usePocket();
  const [advanced, setAdvanced] = useState(false);
  const working = busy === 'sign-in' ? 'Signing in…' : busy === 'account' || busy === 'credential' ? 'Checking your key…' : null;
  return (
    <StepCard number={1} title="Sign in to Pocket" state={state} summary={credential?.accountLabel ?? 'Use the account you set up your Pocket with.'}>
      {state === 'done'
        ? <Button variant="ghost" size="sm" isDisabled={Boolean(busy) && busy !== 'scan'} onPress={() => void forget()}>Use another account or key</Button> : <>
          {working ? <Working>{working}</Working>
            : <Button variant="primary" isDisabled={Boolean(busy)} onPress={() => void signIn()}>Sign in to Pocket</Button>}
          <AppText className="text-xs leading-5 text-muted">Pocket’s page also asks for access to your cloud recordings. Open Pocket only reads your account ID, once, to work out your Pocket’s key.</AppText>
          <Button variant="ghost" size="sm" onPress={() => setAdvanced(!advanced)}>{advanced ? 'Hide advanced connection' : 'Advanced connection'}</Button>
          {advanced && <OwnKey disabled={Boolean(busy)} />}
        </>}
    </StepCard>
  );
}

/** Looks for the Pocket by itself, so that one tap connects it. */
function RecorderStep({ state }: { state: StepState }) {
  const { busy, nearby, scan, connect } = usePocket();
  const [chosen, setChosen] = useState<string | null>(null);
  const [hasLooked, setHasLooked] = useState(false);
  const hasStarted = useRef(false);
  const look = async () => { hasStarted.current = true; setHasLooked(await scan()); };
  const lookOnce = useEffectEvent(() => { if (!hasStarted.current) void look(); });
  const isReady = state === 'current' && !busy;
  useEffect(() => { if (isReady) lookOnce(); }, [isReady]);
  const connecting = busy === 'connect';
  return (
    <StepCard number={2} title="Connect your Pocket" state={state} last summary="Press its button to wake it, keep it close, and close the official Pocket app.">
      {nearby.map(device => <View key={device.id} className="flex-row items-center gap-3 rounded-xl bg-surface-secondary p-3">
        <PocketDevice width={22} connected={false} color={recorderColor(device.name)} />
        <View className="flex-1 gap-0.5">
          <AppText style={{ fontFamily: 'Inter_600SemiBold' }}>Pocket</AppText>
          {/* The name on the radio only matters for telling two apart. */}
          <AppText className="text-xs text-muted" numberOfLines={1}>{nearby.length > 1 ? device.name : 'Nearby'}</AppText>
        </View>
        {connecting && chosen === device.id ? <Spinner size="sm" />
          : <Button size="sm" isDisabled={!isReady && busy !== 'scan'} accessibilityLabel={nearby.length > 1 ? `Connect ${device.name}` : 'Connect'}
            onPress={() => { setChosen(device.id); void connect(device); }}>Connect</Button>}
      </View>)}
      {busy === 'scan' ? !nearby.length && <Working>Looking for your Pocket…</Working> : connecting ? <Working>Connecting…</Working> : <>
        {hasLooked && !nearby.length && <AppText className="text-sm leading-5" accessibilityLiveRegion="polite">
          No Pocket found. Press its button to wake it, close the official Pocket app, and try again.
        </AppText>}
        <Button variant={nearby.length ? 'ghost' : 'secondary'} size={nearby.length ? 'sm' : 'md'} isDisabled={!isReady} onPress={() => void look()}>
          {hasLooked ? 'Search again' : 'Find my Pocket'}
        </Button>
      </>}
    </StepCard>
  );
}

/** First-run checklist. Completion is the verified saved connection owned by PocketContext. */
export function SetupSteps() {
  const signedIn = Boolean(usePocket().credential);
  return (
    <View>
      <AccountStep state={signedIn ? 'done' : 'current'} />
      <RecorderStep key={String(signedIn)} state={signedIn ? 'current' : 'upcoming'} />
    </View>
  );
}
