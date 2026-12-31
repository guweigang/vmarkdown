export async function picture(bytes){
  const image=await createImageBitmap(new Blob([bytes]))
  const canvas=document.createElement('canvas')
  const scale=Math.min(1,800/Math.max(image.width,image.height))
  canvas.width=image.width*scale;canvas.height=image.height*scale
  const ctx=canvas.getContext('2d')
  ctx.fillStyle='white';ctx.fillRect(0,0,canvas.width,canvas.height)
  ctx.drawImage(image,0,0,canvas.width,canvas.height);image.close()
  return canvas.toDataURL('image/jpeg',.78)
}
