// All persistent data stays in IndexedDB on this device. No network, no cookies.

const DB_NAME = 'moviebenchpro';
const DB_VERSION = 1;
const STORES = ['history', 'favorites', 'resume', 'settings', 'recents'];
const MAX_HISTORY = 100;

let dbPromise = null;
const memory = { history: new Map(), favorites: new Map(), resume: new Map(), settings: new Map(), recents: new Map() };

function openDatabase() {
  if (dbPromise) return dbPromise;
  dbPromise = new Promise((resolve) => {
    if (!('indexedDB' in globalThis)) {
      resolve(null);
      return;
    }
    let request;
    try {
      request = indexedDB.open(DB_NAME, DB_VERSION);
    } catch {
      resolve(null);
      return;
    }
    request.onupgradeneeded = () => {
      const db = request.result;
      if (!db.objectStoreNames.contains('history')) {
        const store = db.createObjectStore('history', { keyPath: 'id' });
        store.createIndex('lastPlayed', 'lastPlayed');
      }
      if (!db.objectStoreNames.contains('favorites')) {
        db.createObjectStore('favorites', { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains('resume')) {
        db.createObjectStore('resume', { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains('settings')) {
        db.createObjectStore('settings', { keyPath: 'key' });
      }
      if (!db.objectStoreNames.contains('recents')) {
        db.createObjectStore('recents', { keyPath: 'name' });
      }
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => resolve(null);
    request.onblocked = () => resolve(null);
  });
  return dbPromise;
}

function run(storeName, mode, action) {
  return openDatabase().then(
    (db) =>
      new Promise((resolve) => {
        if (!db) {
          resolve(action(memory[storeName], true));
          return;
        }
        let result;
        let transaction;
        try {
          transaction = db.transaction(storeName, mode);
          const store = transaction.objectStore(storeName);
          const request = action(store, false);
          if (request && typeof request.onsuccess !== 'undefined') {
            request.onsuccess = () => {
              result = request.result;
            };
          } else {
            result = request;
          }
        } catch {
          resolve(undefined);
          return;
        }
        transaction.oncomplete = () => resolve(result);
        transaction.onabort = () => resolve(undefined);
        transaction.onerror = () => resolve(undefined);
      })
  );
}

export async function upsertHistory(entry) {
  const record = { ...entry, lastPlayed: Date.now() };
  await run('history', 'readwrite', (store, inMemory) => {
    if (inMemory) {
      store.set(record.id, record);
      if (store.size > MAX_HISTORY) {
        const oldest = [...store.values()]
          .sort((a, b) => a.lastPlayed - b.lastPlayed)
          .slice(0, store.size - MAX_HISTORY);
        for (const item of oldest) store.delete(item.id);
      }
      return record;
    }
    return store.put(record);
  });
  const all = await run('history', 'readonly', (store, inMemory) =>
    inMemory ? [...store.values()] : store.getAll()
  );
  if (!Array.isArray(all) || all.length <= MAX_HISTORY) return;
  const stale = all
    .sort((a, b) => a.lastPlayed - b.lastPlayed)
    .slice(0, all.length - MAX_HISTORY);
  await run('history', 'readwrite', (store) => {
    for (const item of stale) {
      store.delete(item.id);
    }
    return stale.length;
  });
}

export async function getHistory(limit = 50) {
  const records = await run('history', 'readonly', (store, inMemory) => {
    if (inMemory) return [...store.values()];
    return store.getAll();
  });
  const list = Array.isArray(records) ? records : [];
  return list.sort((a, b) => b.lastPlayed - a.lastPlayed).slice(0, limit);
}

export async function addFavorite(entry) {
  await run('favorites', 'readwrite', (store, inMemory) => {
    if (inMemory) {
      store.set(entry.id, entry);
      return entry;
    }
    return store.put(entry);
  });
}

export async function removeFavorite(id) {
  await run('favorites', 'readwrite', (store, inMemory) => {
    if (inMemory) {
      store.delete(id);
      return true;
    }
    return store.delete(id);
  });
}

export async function getFavorites() {
  const records = await run('favorites', 'readonly', (store, inMemory) => {
    if (inMemory) return [...store.values()];
    return store.getAll();
  });
  const list = Array.isArray(records) ? records : [];
  return list.sort((a, b) => (b.addedAt || 0) - (a.addedAt || 0));
}

export async function isFavorite(id) {
  const record = await run('favorites', 'readonly', (store, inMemory) => {
    if (inMemory) return store.get(id);
    return store.get(id);
  });
  return Boolean(record);
}

export async function saveResume(id, positionMs) {
  await run('resume', 'readwrite', (store, inMemory) => {
    const record = { id, positionMs: Math.max(0, Math.floor(positionMs)), updatedAt: Date.now() };
    if (inMemory) {
      store.set(id, record);
      return record;
    }
    return store.put(record);
  });
}

export async function getResume(id) {
  const record = await run('resume', 'readonly', (store) => store.get(id));
  return record?.positionMs || 0;
}

export async function getSetting(key, fallback = null) {
  const record = await run('settings', 'readonly', (store) => store.get(key));
  return record ? record.value : fallback;
}

export async function setSetting(key, value) {
  await run('settings', 'readwrite', (store, inMemory) => {
    const record = { key, value };
    if (inMemory) {
      store.set(key, record);
      return record;
    }
    return store.put(record);
  });
}

// Recently used catalogue sites, most recent first (by site name).
export async function pushRecent(name) {
  const trimmed = String(name || '').trim();
  if (!trimmed) return;
  const existing = await getRecents();
  const next = [trimmed, ...existing.filter((n) => n !== trimmed)].slice(0, 12);
  await run('recents', 'readwrite', (store, inMemory) => {
    if (inMemory) {
      store.clear();
      for (const item of next) store.set(item, { name: item, usedAt: Date.now() });
      return true;
    }
    store.clear();
    for (const item of next) store.put({ name: item, usedAt: Date.now() });
    return true;
  });
}

export async function getRecents() {
  const records = await run('recents', 'readonly', (store, inMemory) =>
    inMemory ? [...store.values()] : store.getAll()
  );
  const list = Array.isArray(records) ? records : [];
  return list
    .sort((a, b) => (b.usedAt || 0) - (a.usedAt || 0))
    .map((r) => r.name)
    .filter(Boolean);
}

export async function clearAll() {
  await Promise.all(
    STORES.map((name) =>
      run(name, 'readwrite', (store, inMemory) => {
        if (inMemory) {
          store.clear();
          return true;
        }
        return store.clear();
      })
    )
  );
}
