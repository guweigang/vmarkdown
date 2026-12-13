"use strict";

window.renderMermaid = async (source, dark) => {
    mermaid.initialize({
        startOnLoad: false,
        securityLevel: "strict",
        suppressErrorRendering: true,
        maxTextSize: 50000,
        htmlLabels: false,
        flowchart: { htmlLabels: false },
        theme: dark ? "dark" : "default",
        secure: [
            "secure", "securityLevel", "startOnLoad", "maxTextSize", "maxEdges",
            "suppressErrorRendering", "dompurifyConfig", "htmlLabels", "flowchart"
        ]
    });

    const { svg } = await mermaid.render("vmd-diagram", source);
    const root = new DOMParser().parseFromString(svg, "image/svg+xml").documentElement;
    if (root.localName !== "svg") throw new Error("Invalid diagram SVG");
    const box = root.getAttribute("viewBox")?.trim().split(/[\s,]+/).map(Number);
    const width = box?.[2] || parseFloat(root.getAttribute("width"));
    const height = box?.[3] || parseFloat(root.getAttribute("height"));
    if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
        throw new Error("Invalid diagram dimensions");
    }

    root.setAttribute("width", width);
    root.setAttribute("height", height);
    const image = new Image();
    await new Promise((resolve, reject) => {
        image.onload = resolve;
        image.onerror = () => reject(new Error("Could not rasterize diagram SVG"));
        image.src = "data:image/svg+xml;charset=utf-8," +
            encodeURIComponent(new XMLSerializer().serializeToString(root));
    });

    const scale = Math.min(2, 4096 / width, 4096 / height, Math.sqrt(8000000 / (width * height)));
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.ceil(width * scale));
    canvas.height = Math.max(1, Math.ceil(height * scale));
    const context = canvas.getContext("2d");
    context.drawImage(image, 0, 0, canvas.width, canvas.height);
    const pixels = context.getImageData(0, 0, canvas.width, canvas.height).data;
    let opaque = false;
    for (let i = 3; i < pixels.length && !opaque; i += 4) opaque = pixels[i] !== 0;
    if (!opaque) {
        throw new Error("Mermaid produced an empty graphic");
    }
    return {
        png: canvas.toDataURL("image/png").split(",")[1],
        width: Math.max(1, width * Math.min(1, scale)),
        height: Math.max(1, height * Math.min(1, scale))
    };
};
