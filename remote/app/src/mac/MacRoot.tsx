// The Mac app as it starts: the line to the agent on this Mac, found where the agent says it
// listens (ui.json): read by the app's own side in the Mac app (src-tauri), or asked of the dev
// server in a browser (VITE_LOCAL=1, vite.config.ts).

import { useEffect, useMemo } from 'react';
import type { MacLinkPlace } from '@towercollect/protocol';
import { useMacAlerts } from './alerts';
import { MacConnection, type FindPlace } from './link';
import { MacApp } from './MacApp';
import { useMacRemote } from './macRemote';
import { isMacApp } from './platform';
import { tauriSetup } from './permissions';


const findPlace: FindPlace = async () => {
  if (isMacApp()) {
    const { invoke } = await import('@tauri-apps/api/core');
    return invoke<MacLinkPlace | null>('mac_link_place');
  }
  const answer = await fetch('/__mac-link', { cache: 'no-store' });
  return answer.ok ? ((await answer.json()) as MacLinkPlace | null) : null;
};

function Linked({ connection }: { connection: MacConnection }) {
  const { remote, mac, viewer } = useMacRemote(connection);
  useMacAlerts(remote.data, mac, isMacApp());
  return <MacApp remote={remote} data={mac} viewer={viewer} setup={isMacApp() ? tauriSetup : null} onRetry={() => connection.retry()} />;
}

export default function MacRoot() {
  const connection = useMemo(() => new MacConnection(findPlace), []);
  useEffect(() => {
    connection.start();
    return () => connection.close();
  }, [connection]);
  return <Linked connection={connection} />;
}
