import { describe, it } from 'node:test';
import assert from 'node:assert/strict';

import {
  BT_SERVICE_UUIDS,
  createCapacitorBleAdapter
} from '../src/utils/iosBleBridge.js';
import { triggerHaptic } from '../src/utils/haptics.js';
import { shareOrDownloadBillBlob } from '../src/utils/onlineBillCanvasRenderer.js';

describe('iOS Capacitor Native BLE Adapter', () => {
  it('reports supported when running on native Capacitor platform even without navigator.bluetooth', () => {
    const adapter = createCapacitorBleAdapter({
      isNativePlatform: () => true,
      BleClient: {}
    });
    assert.equal(adapter.isSupported, true);
  });

  it('connects via BleClient, discovers writable characteristic, and remembers deviceId', async () => {
    const calls = [];
    const mockStorage = new Map();
    const BleClient = {
      initialize: async () => { calls.push(['initialize']); },
      requestDevice: async (opts) => {
        calls.push(['requestDevice', opts]);
        return { deviceId: 'ble-printer-001', name: 'XP-58IIH BLE' };
      },
      connect: async (deviceId, onDisconnect) => {
        calls.push(['connect', deviceId, typeof onDisconnect]);
      },
      getServices: async (deviceId) => {
        calls.push(['getServices', deviceId]);
        return [
          {
            uuid: BT_SERVICE_UUIDS[0],
            characteristics: [
              { uuid: '00002af0-0000-1000-8000-00805f9b34fb', properties: { read: true, write: false, writeWithoutResponse: false } },
              { uuid: '00002af1-0000-1000-8000-00805f9b34fb', properties: { write: false, writeWithoutResponse: true } }
            ]
          }
        ];
      },
      writeWithoutResponse: async (deviceId, service, charUuid, dataView) => {
        calls.push(['writeWithoutResponse', deviceId, service, charUuid, dataView.byteLength]);
      },
      write: async (deviceId, service, charUuid, dataView) => {
        calls.push(['write', deviceId, service, charUuid, dataView.byteLength]);
      },
      disconnect: async (deviceId) => {
        calls.push(['disconnect', deviceId]);
      }
    };

    const adapter = createCapacitorBleAdapter({
      isNativePlatform: () => true,
      BleClient,
      storage: {
        getItem: (k) => mockStorage.get(k) ?? null,
        setItem: (k, v) => mockStorage.set(k, String(v)),
        removeItem: (k) => mockStorage.delete(k)
      }
    });

    const res = await adapter.connect();
    assert.equal(res.success, true);
    assert.equal(res.deviceName, 'XP-58IIH BLE');
    assert.equal(adapter.isConnected(), true);
    assert.equal(mockStorage.get('goc_pos_bt_device_id'), 'ble-printer-001');

    // Write chunk selects writeWithoutResponse when characteristic only has writeWithoutResponse
    const payload = new Uint8Array([0x1b, 0x40, 0x41, 0x0a]);
    await adapter.writeChunk(payload);
    assert.equal(calls.some((c) => c[0] === 'writeWithoutResponse' && c[4] === 4), true);

    await adapter.disconnect();
    assert.equal(adapter.isConnected(), false);
    assert.equal(calls.some((c) => c[0] === 'disconnect' && c[1] === 'ble-printer-001'), true);
  });

  it('uses BleClient.write when characteristic supports write (with response) and not writeWithoutResponse', async () => {
    const writes = [];
    const BleClient = {
      initialize: async () => {},
      requestDevice: async () => ({ deviceId: 'ble-002', name: 'Gprinter BLE' }),
      connect: async () => {},
      getServices: async () => [
        {
          uuid: BT_SERVICE_UUIDS[2],
          characteristics: [
            { uuid: '49535343-8841-43f4-a8d4-ecbe34729bb3', properties: { write: true, writeWithoutResponse: false } }
          ]
        }
      ],
      write: async (deviceId, service, charUuid, dataView) => {
        writes.push({ deviceId, service, charUuid, len: dataView.byteLength });
      },
      writeWithoutResponse: async () => {
        throw new Error('Should not call writeWithoutResponse');
      }
    };

    const adapter = createCapacitorBleAdapter({ isNativePlatform: () => true, BleClient });
    await adapter.connect();
    await adapter.writeChunk(new Uint8Array([1, 2, 3]));
    assert.equal(writes.length, 1);
    assert.equal(writes[0].len, 3);
  });

  it('returns { success: false, needPairing: true } gracefully when reconnect fails or no saved deviceId', async () => {
    const BleClient = {
      initialize: async () => {},
      connect: async () => { throw new Error('Peripheral not found'); }
    };
    const adapter = createCapacitorBleAdapter({
      isNativePlatform: () => true,
      BleClient,
      storage: {
        getItem: () => null,
        setItem: () => {},
        removeItem: () => {}
      }
    });

    const res1 = await adapter.reconnect();
    assert.deepEqual(res1, { success: false, needPairing: true });

    const adapterWithId = createCapacitorBleAdapter({
      isNativePlatform: () => true,
      BleClient,
      storage: {
        getItem: (k) => (k === 'goc_pos_bt_device_id' ? 'missing-id' : 'Saved Printer'),
        setItem: () => {},
        removeItem: () => {}
      }
    });
    const res2 = await adapterWithId.reconnect();
    assert.deepEqual(res2, { success: false, needPairing: true });
  });
});

describe('iOS Capacitor Haptics & Share Sheet Adapters', () => {
  it('routes triggerHaptic to Capacitor Haptics on native platform', async () => {
    const calls = [];
    const mockHaptics = {
      impact: async (opts) => calls.push(['impact', opts.style]),
      notification: async (opts) => calls.push(['notification', opts.type])
    };
    await triggerHaptic('light', { isNativePlatform: () => true, Haptics: mockHaptics });
    await triggerHaptic('success', { isNativePlatform: () => true, Haptics: mockHaptics });
    await triggerHaptic('error', { isNativePlatform: () => true, Haptics: mockHaptics });

    assert.deepEqual(calls, [
      ['impact', 'LIGHT'],
      ['notification', 'SUCCESS'],
      ['notification', 'ERROR']
    ]);
  });

  it('writes clean base64 PNG (without data URL prefix) to Cache and shares via iOS Share Sheet', async () => {
    const writes = [];
    const shares = [];
    const blob = new Blob([new Uint8Array([137, 80, 78, 71])], { type: 'image/png' });

    const outName = await shareOrDownloadBillBlob(blob, 'goc-bill-001.png', {
      isNativePlatform: () => true,
      Filesystem: {
        writeFile: async (opts) => {
          writes.push(opts);
          return { uri: `file:///var/mobile/Library/Caches/${opts.path}` };
        }
      },
      Directory: { Cache: 'CACHE' },
      Share: {
        share: async (opts) => {
          shares.push(opts);
        }
      }
    });

    assert.equal(outName, 'goc-bill-001.png');
    assert.equal(writes.length, 1);
    assert.equal(writes[0].directory, 'CACHE');
    assert.equal(writes[0].data.startsWith('data:'), false);
    assert.equal(shares.length, 1);
    assert.deepEqual(shares[0].files, ['file:///var/mobile/Library/Caches/goc-bill-001.png']);
  });
});
