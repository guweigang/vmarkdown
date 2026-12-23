// vmarkdown-plugin: {"apiVersion":3,"id":"org.vmarkdown.tiered-discount","name":"阶梯折扣 / Tiered discount","functions":[{"name":"TIERED_DISCOUNT","parameters":["number"]}]}
function formula(amount: number): number {
  if (amount < 0) throw new Error("Amount must be non-negative.");
  const rate = amount >= 1000 ? 0.08 : amount >= 500 ? 0.04 : 0;
  return Math.round(amount * rate * 100) / 100;
}
