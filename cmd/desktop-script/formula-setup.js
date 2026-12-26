Object.defineProperty(globalThis, "Date", { value: undefined, writable: false, configurable: false });
Object.defineProperty(Math, "random", { value: undefined, writable: false, configurable: false });
Object.defineProperty(globalThis, "__vmd_formula_call", {
  value: (() => {
    const parse = JSON.parse;
    const stringify = JSON.stringify;
    const finite = Number.isFinite;
    const integer = Number.isSafeInteger;
    const isArray = Array.isArray;
    const args = parse(__vmd_input);
    const types = parse(__vmd_parameters);
    if (!isArray(args) || args.length !== types.length) {
      throw new Error("Expected a JSON argument array matching the formula signature.");
    }
    for (let i = 0; i < args.length; i++) {
      const arg = args[i];
      if (types[i] === "number" && finite(arg)) continue;
      if (types[i] === "range" && arg && integer(arg.rows) && integer(arg.cols)
        && arg.rows > 0 && arg.cols > 0 && arg.rows * arg.cols <= 10000
        && isArray(arg.cells) && arg.cells.length === arg.rows * arg.cols
        && arg.cells.every(cell => cell === null || finite(cell))) continue;
      throw new Error("Invalid formula argument " + (i + 1) + " (" + types[i] + ").");
    }
    return fn => {
      if (typeof fn !== "function") throw new Error("Expected a formula(...args) entry point.");
      const value = fn(...args);
      if (!finite(value)) throw new Error("A formula must return a finite number.");
      return stringify(value);
    };
  })()
});
