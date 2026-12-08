/**
 * GÓC POS — Online Bill Canvas Graphic Renderer & Exporter
 * Renders high-fidelity, high-DPI (2x Retina) digital receipts as standalone PNG images.
 * Editorial Cafe Typography Scale & Compact Space Optimization:
 * - Ambient Pastel Aurora Glow background (135deg gradient + soft radial glows)
 * - Centered white card with 30px rounded corners & subtle shadow
 * - Subtle GÓC brand watermark (opacity 0.09) at center of the card
 * - Minimalist centered Header: Store name in 800 17.5px, address & hotline in 11.5px
 * - Single-row Metadata block: Date/Time (left) — Order ID (right) (Completely removes 'Khu vực')
 * - Item titles in 700 12.5px with 11px unit prices and neat dashed dividers
 * - Harmonized Grand Total: Label 13px bold — Amount in 900 18.5px #214E34
 * - Streamlined status badge: 32px height, 10px rounded corners, 700 11.5px font
 * - Compact vertical rhythm (8-10px gaps) for a sleek, premium, non-stretched poster look
 * - Dynamic height hugging content with uniform 32px canvas padding (no dead bottom whitespace)
 * - Standard filename: GOC-HoaDon-[MaDon].png
 */

import { formatVND } from './currency.js';
import { formatReceiptDateTime } from './receiptEngine.js';
import { Capacitor } from '@capacitor/core';
import { Filesystem, Directory } from '@capacitor/filesystem';
import { Share } from '@capacitor/share';

const FONT_FAMILY = '"Inter", -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif';

// Global cache for GÓC watermark logo image
let cachedLogoImage = null;
let logoLoadPromise = null;

/**
 * Preloads the official GÓC brand logo for canvas watermarking
 * @returns {Promise<HTMLImageElement|null>}
 */
export function preloadLogoImage() {
  if (typeof window === 'undefined' || typeof Image === 'undefined') {
    return Promise.resolve(null);
  }
  if (cachedLogoImage && cachedLogoImage.complete && cachedLogoImage.naturalWidth > 0) {
    return Promise.resolve(cachedLogoImage);
  }
  if (logoLoadPromise) {
    return logoLoadPromise;
  }

  logoLoadPromise = new Promise((resolve) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => {
      cachedLogoImage = img;
      resolve(img);
    };
    img.onerror = () => {
      resolve(null);
    };
    img.src = '/images/goc-logo.png';
  });

  return logoLoadPromise;
}

/**
 * Word wraps text for canvas rendering
 */
function wrapText(ctx, text = '', maxWidth = 340) {
  if (!text) return [];
  const words = String(text).split(' ');
  const lines = [];
  let currentLine = words[0] || '';

  for (let i = 1; i < words.length; i++) {
    const word = words[i];
    const testLine = currentLine + ' ' + word;
    const metrics = ctx.measureText(testLine);
    if (metrics.width > maxWidth) {
      lines.push(currentLine);
      currentLine = word;
    } else {
      currentLine = testLine;
    }
  }
  if (currentLine) {
    lines.push(currentLine);
  }
  return lines;
}

/**
 * Draws a rounded rectangle path
 */
function drawRoundedRect(ctx, x, y, width, height, radius) {
  ctx.beginPath();
  ctx.moveTo(x + radius, y);
  ctx.lineTo(x + width - radius, y);
  ctx.quadraticCurveTo(x + width, y, x + width, y + radius);
  ctx.lineTo(x + width, y + height - radius);
  ctx.quadraticCurveTo(x + width, y + height, x + width - radius, y + height);
  ctx.lineTo(x + radius, y + height);
  ctx.quadraticCurveTo(x, y + height, x, y + height - radius);
  ctx.lineTo(x, y + radius);
  ctx.quadraticCurveTo(x, y, x + radius, y);
  ctx.closePath();
}

/**
 * Draws a horizontal dashed line across content width
 */
function drawDashedLine(ctx, x1, y, x2, color = '#E2E8F0', dash = [4, 4], lineWidth = 1) {
  ctx.save();
  ctx.strokeStyle = color;
  ctx.lineWidth = lineWidth;
  ctx.setLineDash(dash);
  ctx.beginPath();
  ctx.moveTo(x1, y);
  ctx.lineTo(x2, y);
  ctx.stroke();
  ctx.restore();
}

/**
 * Draws a soft glowing radial spot on the background canvas
 */
function drawGlowSpot(ctx, x, y, radius, colorHex, alpha = 0.35) {
  ctx.save();
  const grad = ctx.createRadialGradient(x, y, 0, x, y, radius);
  grad.addColorStop(0, colorHex);
  grad.addColorStop(0.5, colorHex);
  grad.addColorStop(1, 'transparent');
  ctx.globalAlpha = alpha;
  ctx.fillStyle = grad;
  ctx.beginPath();
  ctx.arc(x, y, radius, 0, Math.PI * 2);
  ctx.fill();
  ctx.restore();
}

/**
 * Calculates compact dynamic height required to render receipt without cutoffs or dead whitespace
 */
function calculateReceiptLayout(model, printableWidth, ctx) {
  const storeAddress = model.store?.storeAddress || '76A Võ Văn Dũng, P. An Nhơn, Gia Lai';

  ctx.font = `500 11.5px ${FONT_FAMILY}`;
  const addressLines = wrapText(ctx, `ĐC: ${storeAddress}`, printableWidth);

  let height = 0;
  // Card top internal padding
  height += 22;

  // Header: Store Name, Address, Hotline
  height += 22; // Store Name
  height += addressLines.length * 15; // Store Address
  height += 15; // Contact Hotline
  height += 10; // Spacing before dashed separator

  // Separator
  height += 10;

  // Meta block: Single row (Date & Order ID)
  height += 18;
  height += 10; // Separator

  // Items
  const items = model.items || [];
  for (const it of items) {
    ctx.font = `700 12.5px ${FONT_FAMILY}`;
    const nameLines = wrapText(ctx, (it.name || 'MÓN').toUpperCase(), printableWidth - 85);
    height += nameLines.length * 17; // Item Name
    height += 16; // Qty x Unit Price line
    if (it.toppings && it.toppings.length > 0) {
      height += it.toppings.length * 14; // Toppings
    }
    if (it.notes) {
      height += 14; // Notes
    }
    height += 10; // Dashed separator between items
  }

  // Financial summary
  height += 4;
  height += 18; // Subtotal
  if (model.discountAmount > 0) {
    height += 16; // Discount
  }
  if (model.surcharge > 0) {
    height += 16; // Surcharge
  }
  height += 10; // Separator before total
  height += 28; // Harmonized Grand Total
  height += 12; // Spacing before badge

  // Payment Status Badge (Streamlined height 32px)
  height += 32;

  // Footer note
  height += 14; // Spacing
  height += 15; // Thank you text
  height += 14; // Branding text
  height += 22; // Card bottom internal padding

  return Math.ceil(height);
}

/**
 * Renders high-DPI HTML5 Canvas for the Digital Receipt with Pastel Aurora Glow
 * @param {object} model - Canonical receipt model from receiptEngine
 * @param {HTMLImageElement|null} [logoImg=null] - Optional preloaded logo image for watermark
 * @returns {HTMLCanvasElement}
 */
export function renderOnlineBillToCanvas(model, logoImg = cachedLogoImage) {
  if (typeof document === 'undefined') return null;

  // Visual layout dimensions in CSS pixels
  const CARD_WIDTH = 416;
  const CANVAS_PADDING_X = 32;
  const CANVAS_PADDING_Y = 32;
  const CANVAS_WIDTH = CARD_WIDTH + CANVAS_PADDING_X * 2; // 480px
  const CARD_INTERNAL_PADDING = 22;
  const PRINTABLE_WIDTH = CARD_WIDTH - CARD_INTERNAL_PADDING * 2;
  const SCALE = 2; // 2x Retina rendering for crisp typography

  // 1. Measure required card height dynamically based on exact content
  const measureCanvas = document.createElement('canvas');
  const mctx = measureCanvas.getContext('2d');
  const cardHeight = calculateReceiptLayout(model, PRINTABLE_WIDTH, mctx);
  const canvasHeight = cardHeight + CANVAS_PADDING_Y * 2;

  // 2. Setup actual canvas with Retina backing
  const canvas = document.createElement('canvas');
  canvas.width = CANVAS_WIDTH * SCALE;
  canvas.height = canvasHeight * SCALE;
  const ctx = canvas.getContext('2d');
  ctx.scale(SCALE, SCALE);

  ctx.imageSmoothingEnabled = true;
  ctx.imageSmoothingQuality = 'high';

  // 3. Render Pastel Aurora Glow Background (Static representation of conic/radial gradients)
  const bgGrad = ctx.createLinearGradient(0, 0, CANVAS_WIDTH, canvasHeight);
  bgGrad.addColorStop(0, '#FFE8F3'); // Soft pink
  bgGrad.addColorStop(0.48, '#EDF6FC'); // Soft clean ice
  bgGrad.addColorStop(1, '#D9F3FF'); // Soft baby blue
  ctx.fillStyle = bgGrad;
  ctx.fillRect(0, 0, CANVAS_WIDTH, canvasHeight);

  // Soft glowing aurora spots replicating pastel conic blur
  drawGlowSpot(ctx, CANVAS_WIDTH * 0.15, canvasHeight * 0.15, 180, '#FF9AA2', 0.38); // Soft pink
  drawGlowSpot(ctx, CANVAS_WIDTH * 0.85, canvasHeight * 0.20, 200, '#FFDAC1', 0.42); // Pastel peach
  drawGlowSpot(ctx, CANVAS_WIDTH * 0.08, canvasHeight * 0.55, 170, '#E2F0CB', 0.32); // Mint green
  drawGlowSpot(ctx, CANVAS_WIDTH * 0.90, canvasHeight * 0.85, 210, '#A2E4FF', 0.38); // Baby blue
  drawGlowSpot(ctx, CANVAS_WIDTH * 0.20, canvasHeight * 0.82, 190, '#C9AFFF', 0.35); // Lavender

  // Subtle ambient radial overlay
  const ambientOverlay = ctx.createRadialGradient(
    CANVAS_WIDTH / 2, canvasHeight / 2, 70,
    CANVAS_WIDTH / 2, canvasHeight / 2, canvasHeight / 1.5
  );
  ambientOverlay.addColorStop(0, 'rgba(255, 255, 255, 0.25)');
  ambientOverlay.addColorStop(1, 'rgba(0, 0, 0, 0.04)');
  ctx.fillStyle = ambientOverlay;
  ctx.fillRect(0, 0, CANVAS_WIDTH, canvasHeight);

  // 4. Centered White Card with 30px rounded corners & soft shadow
  const cardX = CANVAS_PADDING_X;
  const cardY = CANVAS_PADDING_Y;
  const cardW = CARD_WIDTH;
  const cardH = cardHeight;
  const cardRadius = 30;

  // Drop shadow
  ctx.save();
  ctx.fillStyle = '#FFFFFF';
  ctx.shadowColor = 'rgba(100, 116, 139, 0.16)';
  ctx.shadowBlur = 22;
  ctx.shadowOffsetX = 0;
  ctx.shadowOffsetY = 8;
  drawRoundedRect(ctx, cardX, cardY, cardW, cardH, cardRadius);
  ctx.fill();
  ctx.restore();

  // Crisp subtle border
  ctx.save();
  ctx.strokeStyle = 'rgba(255, 255, 255, 0.85)';
  ctx.lineWidth = 1.5;
  drawRoundedRect(ctx, cardX, cardY, cardW, cardH, cardRadius);
  ctx.stroke();
  ctx.restore();

  // 5. Watermark Logo at Center of the Card (Opacity 0.09 exactly)
  const cardCenterX = cardX + cardW / 2;
  const cardCenterY = cardY + cardH / 2;
  const watermarkSize = Math.min(cardW * 0.62, 230);

  ctx.save();
  if (logoImg && logoImg.complete && logoImg.naturalWidth > 0) {
    ctx.globalAlpha = 0.09; // Exactly 0.09 per user specification
    ctx.drawImage(
      logoImg,
      cardCenterX - watermarkSize / 2,
      cardCenterY - watermarkSize / 2,
      watermarkSize,
      watermarkSize
    );
  } else {
    // Elegant vector text fallback watermark if image is unavailable
    ctx.globalAlpha = 0.07;
    ctx.fillStyle = '#214E34';
    ctx.font = `900 80px ${FONT_FAMILY}`;
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText('GÓC', cardCenterX, cardCenterY - 10);
    ctx.font = `800 16px ${FONT_FAMILY}`;
    ctx.fillText('— PHÊ • TRÀ —', cardCenterX, cardCenterY + 40);
  }
  ctx.restore();

  // 6. Draw Content Inside White Card
  let curY = cardY + 22;
  const contentLeft = cardX + CARD_INTERNAL_PADDING;
  const contentRight = cardX + cardW - CARD_INTERNAL_PADDING;
  const printableWidth = contentRight - contentLeft;

  // ================= HEADER =================
  const storeName = (model.store?.storeName || 'GÓC PHÊ – TRÀ').toUpperCase();
  const storeAddress = model.store?.storeAddress || '76A Võ Văn Dũng, P. An Nhơn, Gia Lai';
  const contactPhone = model.store?.contactPhone || '0369623489';

  ctx.fillStyle = '#0F172A';
  ctx.font = `800 17.5px ${FONT_FAMILY}`;
  ctx.textAlign = 'center';
  ctx.fillText(storeName, cardCenterX, curY);
  curY += 17;

  ctx.fillStyle = '#64748B';
  ctx.font = `500 11.5px ${FONT_FAMILY}`;
  const addressLines = wrapText(ctx, `ĐC: ${storeAddress}`, printableWidth);
  for (const line of addressLines) {
    ctx.fillText(line, cardCenterX, curY);
    curY += 15;
  }
  ctx.font = `600 11.5px ${FONT_FAMILY}`;
  ctx.fillStyle = '#475569';
  ctx.fillText(`Hotline: ${contactPhone}`, cardCenterX, curY);
  curY += 12;

  // Dashed separator after store info
  drawDashedLine(ctx, contentLeft, curY, contentRight, '#E2E8F0', [4, 4]);
  curY += 12;

  // ================= METADATA BLOCK (SINGLE ROW, NO KHU VỰC) =================
  const formattedDateTime = formatReceiptDateTime(model.receiptIssuedAt || model.orderCreatedAt);
  const orderCode = model.orderId ? `#${model.orderId}` : '#ORD-GOC';

  ctx.font = `600 11.5px ${FONT_FAMILY}`;
  ctx.fillStyle = '#64748B';
  ctx.textAlign = 'left';
  ctx.fillText(`Ngày: ${formattedDateTime}`, contentLeft, curY);

  ctx.textAlign = 'right';
  ctx.font = `700 11.5px ${FONT_FAMILY}`;
  ctx.fillStyle = '#0F172A';
  ctx.fillText(`Mã đơn: ${orderCode}`, contentRight, curY);
  curY += 10;

  drawDashedLine(ctx, contentLeft, curY, contentRight, '#E2E8F0', [4, 4]);
  curY += 12;

  // ================= ITEMS LIST =================
  const items = model.items || [];
  for (let i = 0; i < items.length; i++) {
    const it = items[i];
    const itemName = (it.name || 'Món').toUpperCase();
    const qty = it.quantity || 1;
    const unitPrice = it.effectiveUnitPrice || it.price || 0;
    const lineTotal = it.lineTotal || (qty * unitPrice);

    // Item Title (Left) + Line Total (Right)
    ctx.font = `700 12.5px ${FONT_FAMILY}`;
    ctx.fillStyle = '#0F172A';
    ctx.textAlign = 'left';

    const nameLines = wrapText(ctx, itemName, printableWidth - 85);
    for (let l = 0; l < nameLines.length; l++) {
      ctx.fillText(nameLines[l], contentLeft, curY);
      if (l === 0) {
        ctx.textAlign = 'right';
        ctx.fillText(formatVND(lineTotal), contentRight, curY);
        ctx.textAlign = 'left';
      }
      curY += 16;
    }

    // Row: [Quantity] x [Unit Price] (Left)
    ctx.font = `500 11px ${FONT_FAMILY}`;
    ctx.fillStyle = '#64748B';
    ctx.textAlign = 'left';
    ctx.fillText(`${qty} × ${formatVND(unitPrice)}`, contentLeft, curY);
    curY += 14;

    // Optional Toppings
    if (it.toppings && it.toppings.length > 0) {
      ctx.font = `500 10.5px ${FONT_FAMILY}`;
      ctx.fillStyle = '#64748B';
      ctx.textAlign = 'left';
      for (const tp of it.toppings) {
        const topPrice = tp.priceOverride || tp.price || 0;
        const tpLabel = `+ ${tp.name}${topPrice > 0 ? ` (${formatVND(topPrice)})` : ''}`;
        ctx.fillText(tpLabel, contentLeft + 6, curY);
        curY += 13;
      }
    }

    // Optional notes
    if (it.notes) {
      ctx.font = `italic 10.5px ${FONT_FAMILY}`;
      ctx.fillStyle = '#64748B';
      ctx.textAlign = 'left';
      ctx.fillText(`Ghi chú: ${it.notes}`, contentLeft + 6, curY);
      curY += 13;
    }

    curY += 2;
    drawDashedLine(ctx, contentLeft, curY, contentRight, '#F1F5F9', [3, 3]);
    curY += 10;
  }

  // ================= FINANCIAL SUMMARY =================
  const subtotal = model.subtotal || 0;
  const discountAmount = model.discountAmount || 0;
  const discountPercent = model.discountPercent || 0;
  const surcharge = model.surcharge || 0;
  const grandTotal = model.total || (subtotal - discountAmount + surcharge);
  const totalItemCount = (model.items || []).reduce((sum, it) => sum + (it.quantity || 1), 0);

  // Subtotal (Tổng tiền hàng)
  ctx.font = `500 11.5px ${FONT_FAMILY}`;
  ctx.fillStyle = '#64748B';
  ctx.textAlign = 'left';
  ctx.fillText(`Tổng tiền hàng (${totalItemCount} món)`, contentLeft, curY);
  ctx.textAlign = 'right';
  ctx.fillStyle = '#0F172A';
  ctx.font = `700 12px ${FONT_FAMILY}`;
  ctx.fillText(formatVND(subtotal), contentRight, curY);
  curY += 16;

  // Discount (if any)
  if (discountAmount > 0) {
    ctx.font = `500 11.5px ${FONT_FAMILY}`;
    ctx.fillStyle = '#059669'; // Emerald
    ctx.textAlign = 'left';
    ctx.fillText(`Chiết khấu (${discountPercent}%)`, contentLeft, curY);
    ctx.textAlign = 'right';
    ctx.font = `700 11.5px ${FONT_FAMILY}`;
    ctx.fillText(`-${formatVND(discountAmount)}`, contentRight, curY);
    curY += 15;
  }

  // Surcharge (if any)
  if (surcharge > 0) {
    ctx.font = `500 11.5px ${FONT_FAMILY}`;
    ctx.fillStyle = '#64748B';
    ctx.textAlign = 'left';
    ctx.fillText('Phụ thu / Phí dịch vụ', contentLeft, curY);
    ctx.textAlign = 'right';
    ctx.font = `700 11.5px ${FONT_FAMILY}`;
    ctx.fillText(`+${formatVND(surcharge)}`, contentRight, curY);
    curY += 15;
  }

  curY += 2;
  drawDashedLine(ctx, contentLeft, curY, contentRight, '#CBD5E1', [4, 4], 1.1);
  curY += 16;

  // GRAND TOTAL (TỔNG CỘNG) — Balanced Proportionate Hierarchy
  ctx.textAlign = 'left';
  ctx.fillStyle = '#0F172A';
  ctx.font = `800 13px ${FONT_FAMILY}`;
  ctx.fillText('TỔNG CỘNG', contentLeft, curY + 2);

  ctx.textAlign = 'right';
  ctx.fillStyle = '#214E34'; // Bold Brand Green
  ctx.font = `900 18.5px ${FONT_FAMILY}`;
  ctx.fillText(formatVND(grandTotal), contentRight, curY);
  curY += 20;

  // ================= PAYMENT STATUS BADGE (Streamlined height 32px) =================
  const isPaid = model.order?.status === 'completed' || model.isPaid;
  const statusW = printableWidth;
  const statusH = 32;
  const badgeX = contentLeft;
  const badgeY = curY;

  ctx.save();
  if (isPaid) {
    ctx.fillStyle = '#ECFDF5'; // Mint pastel bg
    ctx.strokeStyle = '#A7F3D0'; // Mint border
  } else {
    ctx.fillStyle = '#FFFBEB'; // Warm cream/amber pastel bg
    ctx.strokeStyle = '#FDE68A'; // Warm amber border
  }
  ctx.lineWidth = 1.1;
  drawRoundedRect(ctx, badgeX, badgeY, statusW, statusH, 10);
  ctx.fill();
  ctx.stroke();

  ctx.font = `700 11.5px ${FONT_FAMILY}`;
  ctx.textAlign = 'center';
  if (isPaid) {
    ctx.fillStyle = '#065F46'; // Emerald dark text
    const methodStr = model.paymentMethodLabel ? ` • ${model.paymentMethodLabel.toUpperCase()}` : '';
    ctx.fillText(`✔ ĐÃ THANH TOÁN${methodStr}`, badgeX + statusW / 2, badgeY + 20);
  } else {
    ctx.fillStyle = '#92400E'; // Amber dark text
    ctx.fillText('⏳ CHƯA THANH TOÁN', badgeX + statusW / 2, badgeY + 20);
  }
  ctx.restore();
  curY += statusH + 14;

  // ================= FOOTER =================
  ctx.textAlign = 'center';
  ctx.font = `500 11px ${FONT_FAMILY}`;
  ctx.fillStyle = '#64748B';
  ctx.fillText(model.store?.receiptFooter || 'Cảm ơn quý khách và hẹn gặp lại!', cardCenterX, curY);
  curY += 15;

  ctx.font = `500 10px ${FONT_FAMILY}`;
  ctx.fillStyle = '#94A3B8';
  ctx.fillText('Một sản phẩm của GÓC POS', cardCenterX, curY);

  return canvas;
}

/**
 * Generates a standard PNG filename based on order ID: GOC-HoaDon-[MaDon].png
 * @param {string|number} orderId
 * @returns {string}
 */
export function getOnlineBillFileName(orderId) {
  const cleanId = String(orderId || Date.now()).replace(/[^a-zA-Z0-9_-]/g, '');
  return `GOC-HoaDon-${cleanId}.png`;
}

/**
 * Exports canonical receipt model as PNG Blob
 * @param {object} model
 * @returns {Promise<Blob>}
 */
export async function exportOnlineBillBlob(model) {
  const logo = await preloadLogoImage();
  const canvas = renderOnlineBillToCanvas(model, logo);

  if (!canvas) {
    throw new Error('Không thể khởi tạo Canvas trình xuất hóa đơn.');
  }

  return new Promise((resolve, reject) => {
    canvas.toBlob((blob) => {
      if (blob) {
        resolve(blob);
      } else {
        reject(new Error('Lỗi chuyển đổi Canvas sang Blob PNG.'));
      }
    }, 'image/png');
  });
}

/**
 * Exports canonical receipt model as File object ready for Web Share API
 * @param {object} model
 * @returns {Promise<File>}
 */
export async function exportOnlineBillFile(model) {
  const blob = await exportOnlineBillBlob(model);
  const fileName = getOnlineBillFileName(model.orderId || model.order?.id);
  return new File([blob], fileName, { type: 'image/png' });
}

/**
 * Triggers direct browser download of the PNG receipt
 * @param {object} model
 * @returns {Promise<string>} downloaded filename
 */
async function blobToBase64(blob) {
  const buffer = await blob.arrayBuffer();
  const bytes = new Uint8Array(buffer);
  let binary = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  return btoa(binary);
}

export async function shareOrDownloadBillBlob(blob, fileName, deps = {}) {
  const isNative = deps.isNativePlatform ?? (() => Capacitor?.isNativePlatform?.() ?? false);
  const fsPlugin = deps.Filesystem ?? Filesystem;
  const dirEnum = deps.Directory ?? Directory;
  const sharePlugin = deps.Share ?? Share;

  if (isNative()) {
    const base64Data = await blobToBase64(blob);
    const writeResult = await fsPlugin.writeFile({
      path: fileName,
      data: base64Data,
      directory: dirEnum.Cache
    });
    await sharePlugin.share({
      title: fileName,
      files: [writeResult.uri]
    });
    return fileName;
  }

  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = fileName;
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  setTimeout(() => URL.revokeObjectURL(url), 2000);
  return fileName;
}

export async function downloadOnlineBillImage(model, deps = {}) {
  const blob = await exportOnlineBillBlob(model);
  const fileName = getOnlineBillFileName(model.orderId || model.order?.id);
  return shareOrDownloadBillBlob(blob, fileName, deps);
}
