// WASM supports this quantized graph on older Intel Macs.
const fs = require("node:fs");
const path = require("node:path");

async function score(root) {
  const ort = require(path.join(root, "wasm/node_modules/onnxruntime-web"));
  ort.env.wasm.numThreads = 1;
  const dir = path.join(root, "models/voi/onnx");
  const graph = "model_quantized.onnx";
  const read = name => fs.readFileSync(path.join(dir, name));
  const session = await ort.InferenceSession.create(read(graph), {
    executionProviders: ["wasm"],
    externalData: [{path: graph + "_data", data: read(graph + "_data")}]
  });
  const logits = [];
  const tensor = xs => new ort.Tensor("int64", BigInt64Array.from(xs, BigInt), [1, xs.length]);
  try {
    for (const row of JSON.parse(fs.readFileSync(0, "utf8"))) {
      const feeds = {input_ids: tensor(row.ids), attention_mask: tensor(row.mask)};
      const output = await session.run(feeds);
      logits.push(Number(output.logits.data[0]));
      for (const t of [...Object.values(feeds), ...Object.values(output)]) t.dispose();
    }
  } finally {
    await session.release();
  }
  process.stdout.write(JSON.stringify(logits));
}

score(process.argv[2]).catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
