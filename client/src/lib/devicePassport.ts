import type { Stamp } from "./passport";

let database: Promise<IDBDatabase> | undefined;
function open() {
  if (!database)
    database = new Promise<IDBDatabase>((resolve, reject) => {
      const request = indexedDB.open("yournextspot-passport", 1);
      request.onupgradeneeded = () => {
        request.result.createObjectStore("visits", { keyPath: "id" });
        request.result.createObjectStore("photos");
      };
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    }).catch((error) => {
      database = undefined;
      throw error;
    });
  return database;
}
async function read<T>(store: string, key?: string): Promise<T> {
  const db = await open();
  return new Promise((resolve, reject) => {
    const table = db.transaction(store).objectStore(store);
    const request = key ? table.get(key) : table.getAll();
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}
export const deviceVisits = () => read<Stamp[]>("visits");
export const devicePhotos = async (id: string) =>
  (await read<string[] | undefined>("photos", id)) ?? [];

export async function writeDeviceVisit(
  id: string,
  visit: Stamp | null,
  images?: string[],
) {
  const db = await open();
  await new Promise<void>((resolve, reject) => {
    const tx = db.transaction(["visits", "photos"], "readwrite");
    if (visit) {
      tx.objectStore("visits").put(visit);
      if (images) tx.objectStore("photos").put(images, id);
    } else {
      tx.objectStore("visits").delete(id);
      tx.objectStore("photos").delete(id);
    }
    tx.oncomplete = () => resolve();
    tx.onabort = () =>
      reject(tx.error ?? new Error("Your device could not save this visit."));
    tx.onerror = () => reject(tx.error);
  });
}

export async function preparePhoto(file: File): Promise<string> {
  const url = URL.createObjectURL(file);
  try {
    const image = new Image();
    image.src = url;
    await image.decode();
    const scale = Math.min(1, 1080 / Math.max(image.width, image.height));
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(image.width * scale));
    canvas.height = Math.max(1, Math.round(image.height * scale));
    const ctx = canvas.getContext("2d");
    if (!ctx) throw new Error("Unable to read this photo.");
    ctx.fillStyle = "#fff";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(image, 0, 0, canvas.width, canvas.height);
    const jpeg = canvas.toDataURL("image/jpeg", 0.72);
    if (jpeg.length > 800000) throw new Error("Choose a smaller photo.");
    return jpeg;
  } finally {
    URL.revokeObjectURL(url);
  }
}
