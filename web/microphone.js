// Passes microphone samples to the app in blocks. Writes nothing to its
// output, so nothing is played, and keeps nothing.
class Microphone extends AudioWorkletProcessor {
  constructor() {
    super();
    this.block = new Float32Array(2048);
    this.filled = 0;
  }

  process(inputs) {
    // One channel, because averaging microphones would change the level.
    const samples = inputs[0][0];
    if (!samples) return true;
    let read = 0;
    while (read < samples.length) {
      const count = Math.min(this.block.length - this.filled, samples.length - read);
      this.block.set(samples.subarray(read, read + count), this.filled);
      this.filled += count;
      read += count;
      if (this.filled === this.block.length) {
        this.port.postMessage(this.block, [this.block.buffer]);
        this.block = new Float32Array(2048);
        this.filled = 0;
      }
    }
    return true;
  }
}
registerProcessor('microphone', Microphone);
