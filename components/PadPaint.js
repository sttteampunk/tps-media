.pragma library

// All matte deck buttons share their surface, rim and glyph colors.
function paint(ctx, offset, size, fgCol, accCol, isLight, isActive, isHovered, isPressed) {
  const capGrad = ctx.createLinearGradient(offset, offset, offset + size, offset + size)
  if (isLight) {
    const topL = isPressed ? 196 : (isHovered ? 236 : 224)
    const botL = isPressed ? 182 : (isHovered ? 210 : 196)
    capGrad.addColorStop(0.0, "rgba(" + topL + "," + topL + "," + (topL + 2) + ",0.98)")
    capGrad.addColorStop(1.0, "rgba(" + botL + "," + botL + "," + (botL + 3) + ",0.98)")
  } else {
    const topD = isPressed ? 22 : (isHovered ? 44 : 34)
    const botD = isPressed ? 14 : (isHovered ? 26 : 19)
    capGrad.addColorStop(0.0, "rgba(" + topD + "," + topD + "," + (topD + 3) + ",0.98)")
    capGrad.addColorStop(1.0, "rgba(" + botD + "," + botD + "," + (botD + 2) + ",0.98)")
  }

  const bevelGrad = ctx.createLinearGradient(offset, offset, offset + size, offset + size)
  if (isLight) {
    bevelGrad.addColorStop(0.0, "rgba(255, 255, 255, 0.85)")
    bevelGrad.addColorStop(0.55, "rgba(0, 0, 0, 0.08)")
    bevelGrad.addColorStop(1.0, "rgba(0, 0, 0, 0.24)")
  } else if (isActive) {
    bevelGrad.addColorStop(0.0, Qt.rgba(accCol.r, accCol.g, accCol.b, 0.42))
    bevelGrad.addColorStop(0.55, Qt.rgba(accCol.r, accCol.g, accCol.b, 0.12))
    bevelGrad.addColorStop(1.0, "rgba(0, 0, 0, 0.48)")
  } else {
    bevelGrad.addColorStop(0.0, isHovered ? "rgba(255, 255, 255, 0.24)" : "rgba(255, 255, 255, 0.15)")
    bevelGrad.addColorStop(0.55, "rgba(255, 255, 255, 0.03)")
    bevelGrad.addColorStop(1.0, "rgba(0, 0, 0, 0.50)")
  }

  const ink = isActive ? accCol : fgCol
  return {
    cap: capGrad,
    bevel: bevelGrad,
    shadow: isLight ? "rgba(0, 0, 0, 0.16)" : "rgba(0, 0, 0, 0.58)",
    wash: Qt.rgba(accCol.r, accCol.g, accCol.b, isLight ? 0.14 : 0.12),
    icon: Qt.rgba(ink.r, ink.g, ink.b, isActive ? 1 : isHovered ? 0.95 : 0.78)
  }
}
