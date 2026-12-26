// Checks the drafted security rules and the item-move transaction on the local
// Firestore emulator. `move` is a JavaScript port of moveItem in
// firestore_movement_repository.dart. Emulator timings are not cloud timings.
import { readFileSync, writeFileSync } from "node:fs";
import { initializeTestEnvironment, assertFails, assertSucceeds } from "@firebase/rules-unit-testing";
import { collection, deleteDoc, doc, getDoc, getDocs, increment, runTransaction, setDoc, updateDoc, Timestamp } from "firebase/firestore";

const MOVES = 200;
const PAIRS = 20;
const HOME = "homes/home-001";
const env = await initializeTestEnvironment({
  projectId: "demo-homestock",
  firestore: { rules: readFileSync("firestore.rules", "utf8"), host: "127.0.0.1", port: 8080 },
});

async function seed(items) {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, HOME), { ownerId: "owner" });
    for (const u of ["A", "B", "C"]) await setDoc(doc(db, `${HOME}/storage_units/${u}`), { item_count: u === "A" ? items : 0 });
    for (let i = 0; i < items; i++) await setDoc(doc(db, `${HOME}/items/i${i}`), { current_storage_id: "A", quantity: 1 });
  });
}

function move(db, item, from, to, check) {
  const at = (path) => doc(db, `${HOME}/${path}`);
  const now = Timestamp.now();
  const record = doc(collection(db, `${HOME}/movement_records`));
  return runTransaction(db, async (tx) => {
    const snap = await tx.get(at(`items/${item}`));
    const target = await tx.get(at(`storage_units/${to}`));
    if (!snap.exists() || !target.exists()) throw new Error("not found");
    if (check && snap.data().current_storage_id !== from) throw new Error("already moved");
    const n = snap.data().quantity;
    tx.update(at(`items/${item}`), { current_storage_id: to, updated_at: now });
    tx.update(at(`storage_units/${from}`), { item_count: increment(-n), updated_at: now });
    tx.update(at(`storage_units/${to}`), { item_count: increment(n), updated_at: now });
    tx.set(record, { home_id: "home-001", item_id: item, from_storage_id: from, to_storage_id: to, moved_at: now });
  });
}

async function wrongUnits() {
  let wrong = 0;
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const items = (await getDocs(collection(db, `${HOME}/items`))).docs.map((d) => d.data());
    for (const u of (await getDocs(collection(db, `${HOME}/storage_units`))).docs) {
      const real = items.filter((i) => i.current_storage_id === u.id).length;
      if (u.data().item_count !== real) wrong++;
    }
  });
  return wrong;
}

const phone1 = env.authenticatedContext("owner").firestore();
const phone2 = env.authenticatedContext("owner").firestore();
const result = { note: "Firestore emulator, not a live cloud project" };

// 1. Sequential moves.
await seed(1);
const times = [];
for (let i = 0, from = "A"; i < MOVES; i++) {
  const to = from === "A" ? "B" : "A";
  const start = performance.now();
  await move(phone1, "i0", from, to, true);
  times.push(performance.now() - start);
  from = to;
}
times.sort((a, b) => a - b);
result.moves = { done: MOVES, wrong_units: await wrongUnits(), median_ms: +times[MOVES / 2].toFixed(1), p95_ms: +times[Math.floor(MOVES * 0.95)].toFixed(1) };

// 2. Two phones move the same item at the same moment, to different units.
for (const check of [false, true]) {
  let bad = 0, refused = 0, both = 0;
  for (let i = 0; i < PAIRS; i++) {
    await seed(1);
    const done = await Promise.allSettled([move(phone1, "i0", "A", "B", check), move(phone2, "i0", "A", "C", check)]);
    const ok = done.filter((d) => d.status === "fulfilled").length;
    refused += 2 - ok;
    both += ok === 2 ? 1 : 0;
    bad += (await wrongUnits()) > 0 ? 1 : 0;
  }
  result[check ? "same_item_with_check" : "same_item_before_fix"] = { pairs: PAIRS, both_succeeded: both, refused, pairs_with_wrong_counts: bad };
}

// 3. Two phones move different items between the same units.
{
  await seed(PAIRS * 2);
  let failed = 0;
  for (let i = 0; i < PAIRS; i++) {
    const done = await Promise.allSettled([move(phone1, `i${2 * i}`, "A", "B", true), move(phone2, `i${2 * i + 1}`, "A", "B", true)]);
    failed += done.filter((d) => d.status === "rejected").length;
  }
  result.different_items = { pairs: PAIRS, failed, wrong_units: await wrongUnits() };
}

// 4. Security rules.
await seed(1);
await move(phone1, "i0", "A", "B", true);
let recordId;
await env.withSecurityRulesDisabled(async (ctx) => { recordId = (await getDocs(collection(ctx.firestore(), `${HOME}/movement_records`))).docs[0].id; });
const other = env.authenticatedContext("someone-else").firestore();
const guest = env.unauthenticatedContext().firestore();
const record = (db) => doc(db, `${HOME}/movement_records/${recordId}`);
const checks = {
  "owner reads an item": assertSucceeds(getDoc(doc(phone1, `${HOME}/items/i0`))),
  "owner reads the log": assertSucceeds(getDoc(record(phone1))),
  "another user reads an item": assertFails(getDoc(doc(other, `${HOME}/items/i0`))),
  "another user reads the home": assertFails(getDoc(doc(other, HOME))),
  "another user changes an item": assertFails(updateDoc(doc(other, `${HOME}/items/i0`), { quantity: 9 })),
  "another user adds a log entry": assertFails(setDoc(doc(other, `${HOME}/movement_records/x`), { a: 1 })),
  "a signed-out user reads an item": assertFails(getDoc(doc(guest, `${HOME}/items/i0`))),
  "owner edits the log": assertFails(updateDoc(record(phone1), { note: "changed" })),
  "owner deletes from the log": assertFails(deleteDoc(record(phone1))),
};
result.rules = {};
for (const [name, check] of Object.entries(checks)) result.rules[name] = await check.then(() => "as expected", (e) => `WRONG: ${e.message}`);

writeFileSync("result.json", JSON.stringify(result, null, 1));
console.log(JSON.stringify(result, null, 1));
await env.cleanup();
const broken = Object.values(result.rules).some((r) => r !== "as expected") || result.moves.wrong_units || result.same_item_with_check.pairs_with_wrong_counts || result.different_items.wrong_units;
process.exit(broken ? 1 : 0);
