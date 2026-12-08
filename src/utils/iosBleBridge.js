/**
 * Capacitor Native BLE Bridge for iOS Thermal Receipt Printers (ESC/POS)
 * Wraps @capacitor-community/bluetooth-le with Web Bluetooth-compatible interface.
 */

export const BT_SERVICE_UUIDS = [
  '000018f0-0000-1000-8000-00805f9b34fb',
  'e7810a0a-4426-4888-8868-34fb4cd201e1',
  '49535343-fe7d-4ae5-8fa9-9fafd205e455',
  '0000af30-0000-1000-8000-00805f9b34fb',
  '0000ff00-0000-1000-8000-00805f9b34fb'
];

const BT_DEVICE_ID_KEY = 'goc_pos_bt_device_id';
const BT_STORAGE_KEY = 'goc_pos_bt_printer_name';

function toDataView(bytes) {
  const arr = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  return new DataView(arr.buffer, arr.byteOffset, arr.byteLength);
}

function findWritableCharacteristic(services = []) {
  for (const service of services) {
    for (const char of service.characteristics || []) {
      const props = char.properties || {};
      if (props.writeWithoutResponse || props.write) {
        return {
          serviceUuid: service.uuid,
          characteristicUuid: char.uuid,
          canWriteWithoutResponse: Boolean(props.writeWithoutResponse),
          canWrite: Boolean(props.write)
        };
      }
    }
  }
  return null;
}

export function createCapacitorBleAdapter({
  isNativePlatform,
  BleClient,
  storage = typeof localStorage !== 'undefined' ? localStorage : null,
  onDisconnectCallback = null
} = {}) {
  const native = typeof isNativePlatform === 'function' ? isNativePlatform() : false;
  let activeDevice = null; // { deviceId, name }
  let activeTarget = null; // { serviceUuid, characteristicUuid, canWriteWithoutResponse, canWrite }
  let initialized = false;

  async function ensureInitialized() {
    if (!initialized && BleClient?.initialize) {
      await BleClient.initialize();
      initialized = true;
    }
  }

  function buildCharacteristicProxy() {
    if (!activeDevice || !activeTarget) return null;
    const deviceId = activeDevice.deviceId;
    const { serviceUuid, characteristicUuid, canWriteWithoutResponse } = activeTarget;
    if (canWriteWithoutResponse && BleClient.writeWithoutResponse) {
      return {
        writeValueWithoutResponse: (chunk) =>
          BleClient.writeWithoutResponse(deviceId, serviceUuid, characteristicUuid, toDataView(chunk))
      };
    }
    return {
      writeValue: (chunk) =>
        BleClient.write(deviceId, serviceUuid, characteristicUuid, toDataView(chunk))
    };
  }

  async function connectToDevice(deviceId, deviceName) {
    await BleClient.connect(deviceId, () => {
      activeDevice = null;
      activeTarget = null;
      onDisconnectCallback?.();
    });
    const services = await BleClient.getServices(deviceId);
    const target = findWritableCharacteristic(services);
    if (!target) {
      try { await BleClient.disconnect(deviceId); } catch (_) {}
      throw new Error('Không tìm thấy kênh ghi dữ liệu (Writable Characteristic) trên máy in.');
    }
    activeDevice = { deviceId, name: deviceName || 'Máy in Bluetooth 57mm' };
    activeTarget = target;
    storage?.setItem(BT_DEVICE_ID_KEY, deviceId);
    storage?.setItem(BT_STORAGE_KEY, activeDevice.name);
    return {
      success: true,
      deviceName: activeDevice.name,
      characteristic: buildCharacteristicProxy()
    };
  }

  return {
    isSupported: Boolean(native && BleClient),

    isConnected() {
      return Boolean(activeDevice && activeTarget);
    },

    getDeviceName() {
      return activeDevice?.name || storage?.getItem(BT_STORAGE_KEY) || null;
    },

    hasPairedDevice() {
      return Boolean(activeDevice?.deviceId || storage?.getItem(BT_DEVICE_ID_KEY));
    },

    getCharacteristic() {
      return buildCharacteristicProxy();
    },

    async connect() {
      await ensureInitialized();
      const device = await BleClient.requestDevice({
        optionalServices: BT_SERVICE_UUIDS
      });
      return connectToDevice(device.deviceId, device.name);
    },

    async reconnect() {
      const savedId = activeDevice?.deviceId || storage?.getItem(BT_DEVICE_ID_KEY);
      if (!savedId) {
        return { success: false, needPairing: true };
      }
      try {
        await ensureInitialized();
        const savedName = activeDevice?.name || storage?.getItem(BT_STORAGE_KEY);
        return await connectToDevice(savedId, savedName);
      } catch {
        activeDevice = null;
        activeTarget = null;
        return { success: false, needPairing: true };
      }
    },

    async writeChunk(bytes) {
      const charProxy = buildCharacteristicProxy();
      if (!charProxy) {
        throw new Error('Máy in Bluetooth chưa kết nối.');
      }
      if (charProxy.writeValueWithoutResponse) {
        return charProxy.writeValueWithoutResponse(bytes);
      }
      return charProxy.writeValue(bytes);
    },

    async disconnect({ clearSaved = false } = {}) {
      const id = activeDevice?.deviceId;
      activeDevice = null;
      activeTarget = null;
      if (id && BleClient?.disconnect) {
        try { await BleClient.disconnect(id); } catch (_) {}
      }
      if (clearSaved) {
        storage?.removeItem(BT_DEVICE_ID_KEY);
        storage?.removeItem(BT_STORAGE_KEY);
      }
    }
  };
}
