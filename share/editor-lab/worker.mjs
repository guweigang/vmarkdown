import host from './generated/host.mjs'
self.onmessage = async ({ data: { seq, source } }) => {
  try {
    if (
      source.includes('\0') ||
      new TextEncoder().encode(source).length > 160000
    )
      throw Error('体验版支持 160 KB 内的文本')
    const lines = []
    await host({ arguments: [source], print: (s) => lines.push(s) })
    self.postMessage({ seq, ...JSON.parse(lines.join('\n')) })
  } catch (error) {
    self.postMessage({ seq, error: error.message })
  }
}
