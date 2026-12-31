import { createRequire } from "node:module";
import { join } from "node:path";

globalThis.__MOQT_JS_VERSION__ = "vectors";
const load = createRequire(import.meta.url);
const from = (name) => load(join(process.argv[2], name));
const { encodeVarint } = from("varint.js");
const { createSetup, encodeSetupPayload } = from("message/setup.js");
const { encodePublishPayload, encodePublishDonePayload } = from("message/publish.js");
const { encodeRequestOkPayload, encodeRequestErrorPayload } = from("message/session.js");
const { encodeObjectDatagram } = from("dataStream/datagram.js");
const { encodeSubgroupHeader, encodeObjectFields } = from("dataStream/subgroup.js");
const { encodeProperties } = from("properties.js");

const utf8 = (text) => new TextEncoder().encode(text);
const join_ = (...parts) => Buffer.concat(parts.map((part) => Buffer.from(part)));
const message = (type, body) => join_(encodeVarint(type), encodeVarint(body.length), body);
const lines = [];
const say = (words, bytes) => lines.push(`${words} => ${Buffer.from(bytes).toString("hex").replace(/(5a){9,}/g, (run) => `[${run.length / 2}]`)}`);

for (const bits of [0, 7, 14, 21, 28, 35, 42, 49, 56, 63]) {
  for (const value of [2n ** BigInt(bits) - 1n, 2n ** BigInt(bits)]) say(`vi64 ${value}`, encodeVarint(value));
}
say(`vi64 ${2n ** 64n - 1n}`, encodeVarint(2n ** 64n - 1n));

for (const name of ["picoruby-moqt", "x".repeat(200)]) {
  say(`setup ${name}`, message(0x2f00, encodeSetupPayload(createSetup({ moqtImplementation: name }))));
}
say("setup", message(0x2f00, encodeSetupPayload(createSetup({ moqtImplementation: false }))));

for (const [request, track, name, timescale, priority, order, group, object] of [
  [1, 1, "sound", 1000, 0, 1],
  [3, 2, "camera", 1000, 128, 2],
  [3, 2, "camera", 1000, 200, 2, 2147483647, 0],
  [300, 70000, "a", 90000, 255, 1, 9, 5],
]) {
  const body = encodePublishPayload({
    requestId: BigInt(request), trackNamespace: { tuple: ["stackchan", "live"].map(utf8) }, trackName: utf8(name), trackAlias: BigInt(track),
    parameters: group === undefined ? [] : [{ type: 0x09, value: join_(encodeVarint(group), encodeVarint(object)) }],
    trackProperties: [{ id: 0x08n, value: BigInt(timescale) }, { id: 0x0en, value: BigInt(priority) }, { id: 0x22n, value: BigInt(order) }],
  });
  say(["publish", request, track, name, timescale, priority, order, group, object].filter((word) => word !== undefined).join(" "), message(0x1d, body));
}

say("request_ok", message(0x07, encodeRequestOkPayload({ type: 0x07, parameters: [], trackProperties: [] })));
for (const [code, retry, reason] of [[0x20, 0, "no"], [0x3, 5001, "not here, not now"]]) {
  say(`request_error ${code} ${retry} ${reason}`, message(0x05, encodeRequestErrorPayload({ errorCode: BigInt(code), retryInterval: BigInt(retry), reasonPhrase: reason })));
}
for (const [status, count, reason] of [[2, 0, ""], [2, 12345, "the camera is off"]]) {
  say(`publish_done ${status} ${count} ${reason}`.trim(), message(0x0b, encodePublishDonePayload({ statusCode: BigInt(status), streamCount: BigInt(count), reasonPhrase: reason })));
}

const properties = (scale, time) => encodeProperties([
  ...(scale < 0 ? [] : [{ id: 0x08n, value: BigInt(scale) }]),
  ...(time < 0 ? [] : [{ id: 0x10n, value: BigInt(time) }]),
]);
for (const [track, group, object, priority, scale, time, last, status, size] of [
  [1, 0, 0, -1, -1, 0, 1, 0, 256],
  [1, 2147483647, 0, -1, -1, 4294967295, 1, 0, 1],
  [7, 200, 3, 9, 48000, 123456, 0, 0, 20],
  [7, 200, 4, 0, -1, -1, 0, 0, 20],
  [7, 200, 0, -1, -1, 5, 0, 0, 0],
  [7, 201, 5, 128, -1, -1, 0, 3, 0],
  [7, 202, 0, -1, -1, -1, 0, 4, 0],
]) {
  const held = properties(scale, time);
  const type = (held.length ? 1 : 0) | (last ? 2 : 0) | (object ? 0 : 4) | (priority < 0 ? 8 : 0) | (size ? 0 : 0x20);
  say(`datagram ${[track, group, object, priority, scale, time, last, status, size].join(" ")}`, encodeObjectDatagram({
    type, trackAlias: BigInt(track), groupId: BigInt(group), objectId: BigInt(object), status,
    ...(priority < 0 ? {} : { publisherPriority: priority }), ...(held.length ? { properties: held } : {}),
    ...(size ? { payload: new Uint8Array(size).fill(0x5a) } : {}),
  }));
}

for (const [track, group, subgroup, priority, scale, time, last, first, objects] of [
  [2, 0, 0, -1, -1, 0, 1, 1, [[0, 0, 2727]]],
  [2, 2147483647, 0, -1, -1, 4294967295, 1, 1, [[0, 0, 16368]]],
  [9, 77, 0, 3, 90000, 1, 0, 0, [[4, 0, 10], [5, 0, 0], [9, 0, 300]]],
  [9, 77, 6, -1, -1, -1, 0, 1, [[1, 0, 10], [2, 3, 0]]],
]) {
  const held = properties(scale, time);
  const type = 0x10 | (held.length ? 1 : 0) | (subgroup ? 4 : 0) | (priority < 0 ? 0x20 : 0);
  const parts = [encodeSubgroupHeader({
    type, trackAlias: BigInt(track), groupId: BigInt(group), firstObject: !!first, endOfGroup: !!last,
    ...(subgroup ? { subgroupId: BigInt(subgroup) } : {}), ...(priority < 0 ? {} : { publisherPriority: priority }),
  })];
  let before = -1;
  for (const [object, status, size] of objects) {
    parts.push(encodeObjectFields(BigInt(before < 0 ? object : object - before - 1), BigInt(size), type, status, held));
    parts.push(new Uint8Array(size).fill(0x5a));
    before = object;
  }
  say(`subgroup ${[track, group, subgroup, priority, scale, time, last, first].join(" ")} ${objects.flat().join(" ")}`, join_(...parts));
}
console.log(lines.join("\n"));
