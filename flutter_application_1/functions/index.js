const crypto = require("node:crypto");
const { initializeApp } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { defineSecret, defineString } = require("firebase-functions/params");
const { HttpsError, onCall, onRequest } = require("firebase-functions/v2/https");

initializeApp();

const db = getFirestore();
const midtransServerKey = defineSecret("MIDTRANS_SERVER_KEY");
const midtransEnvironment = defineString("MIDTRANS_ENVIRONMENT", {
  default: "sandbox",
});

function midtransBaseUrl() {
  return midtransEnvironment.value() === "production"
    ? "https://api.midtrans.com"
    : "https://api.sandbox.midtrans.com";
}

function midtransAuthorization(serverKey) {
  return `Basic ${Buffer.from(`${serverKey}:`).toString("base64")}`;
}

async function midtransRequest(path, serverKey, options = {}) {
  const response = await fetch(`${midtransBaseUrl()}${path}`, {
    ...options,
    headers: {
      authorization: midtransAuthorization(serverKey),
      "content-type": "application/json",
      ...options.headers,
    },
  });
  const body = await response.json();
  if (!response.ok) {
    throw new Error(`Midtrans request failed with status ${response.status}`);
  }
  return body;
}

async function userRole(uid) {
  const user = await db.collection("users").doc(uid).get();
  return user.data()?.role;
}

async function bumpRevision(transaction, markerRef, marker) {
  const revision = Number.isInteger(marker.data()?.revision)
    ? marker.data().revision
    : 0;
  transaction.set(
    markerRef,
    {
      revision: revision + 1,
      updatedAt: new Date().toISOString(),
    },
    { merge: true },
  );
}

exports.createQrisCheckout = onCall(
  { secrets: [midtransServerKey] },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Silakan login terlebih dahulu.");
    }

    const orderId = request.data?.orderId;
    if (typeof orderId !== "string" || orderId.length === 0) {
      throw new HttpsError("invalid-argument", "Nomor pesanan tidak valid.");
    }

    const profile = await db.collection("users").doc(request.auth.uid).get();
    const role = profile.data()?.role;
    const isAdmin = role === "admin";
    const orderRef = db.collection("orders").doc(orderId);
    const orderSnapshot = await orderRef.get();
    if (!orderSnapshot.exists) {
      throw new HttpsError("not-found", "Pesanan tidak ditemukan.");
    }

    const order = orderSnapshot.data();
    if (!isAdmin && profile.data()?.customerId !== order.customerId) {
      throw new HttpsError("permission-denied", "Pesanan bukan milik akun ini.");
    }
    if (order.status === "Pesanan Ditolak") {
      throw new HttpsError("failed-precondition", "Pesanan telah dibatalkan.");
    }

    const total = Number(order.total);
    const paid = Number(order.paid);
    const balance = total - paid;
    if (!Number.isSafeInteger(total) || !Number.isSafeInteger(paid) || balance <= 0) {
      throw new HttpsError("failed-precondition", "Tagihan pesanan tidak valid.");
    }

    const payments = Array.isArray(order.payments) ? order.payments : [];
    const pending = payments.find(
      (payment) =>
        payment.method === "QRIS" &&
        payment.status === "Menunggu Verifikasi" &&
        typeof payment.checkoutUrl === "string" &&
        typeof payment.providerOrderId === "string",
    );
    if (pending) {
      return {
        checkoutUrl: pending.checkoutUrl,
        providerOrderId: pending.providerOrderId,
        paymentStatus: "Menunggu Verifikasi",
      };
    }

    const providerOrderId = `${orderId}--${crypto.randomUUID()}`;
    if (providerOrderId.length > 50) {
      throw new HttpsError(
        "invalid-argument",
        "Nomor pesanan terlalu panjang untuk pembayaran QRIS.",
      );
    }
    const serverKey = midtransServerKey.value();
    let checkout;
    try {
      checkout = await midtransRequest(
        "/snap/v1/transactions",
        serverKey,
        {
          method: "POST",
          body: JSON.stringify({
            transaction_details: {
              order_id: providerOrderId,
              gross_amount: balance,
            },
            item_details: [
              {
                id: orderId,
                price: balance,
                quantity: 1,
                name: `Tagihan laundry ${orderId}`.slice(0, 50),
              },
            ],
            customer_details: {
              first_name: String(order.customerName || "Pelanggan").slice(
                0,
                50,
              ),
              phone: String(order.phone || "").slice(0, 20),
            },
            enabled_payments: ["qris"],
          }),
        },
      );
    } catch (error) {
      console.error("Could not create Midtrans checkout", error);
      throw new HttpsError(
        "unavailable",
        "Checkout QRIS tidak dapat dibuat. Coba lagi nanti.",
      );
    }

    if (
      typeof checkout.redirect_url !== "string" ||
      typeof checkout.token !== "string"
    ) {
      throw new HttpsError(
        "unavailable",
        "Midtrans tidak mengembalikan tautan checkout yang valid.",
      );
    }

    const now = new Date().toISOString();
    const payment = {
      amount: balance,
      method: "QRIS",
      paidAt: now,
      status: "Menunggu Verifikasi",
      providerOrderId,
      checkoutUrl: checkout.redirect_url,
      transactionId: null,
    };
    const markerRef = db.collection("settings").doc("dataSync");
    await db.runTransaction(async (transaction) => {
      const currentOrder = await transaction.get(orderRef);
      const marker = await transaction.get(markerRef);
      const currentData = currentOrder.data();
      if (!currentOrder.exists || currentData.customerId !== order.customerId) {
        throw new HttpsError("aborted", "Pesanan berubah. Muat ulang aplikasi.");
      }
      if (Number(currentData.total) - Number(currentData.paid) !== balance) {
        throw new HttpsError("aborted", "Tagihan berubah. Muat ulang aplikasi.");
      }
      const currentPayments = Array.isArray(currentData.payments)
        ? currentData.payments
        : [];
      const activeCheckout = currentPayments.find(
        (item) =>
          item.method === "QRIS" &&
          item.status === "Menunggu Verifikasi" &&
          item.checkoutUrl,
      );
      if (activeCheckout) {
        throw new HttpsError(
          "already-exists",
          "Pembayaran QRIS sedang menunggu hasil.",
        );
      }
      transaction.update(orderRef, {
        paymentMethod: "QRIS",
        payments: [...currentPayments, payment],
      });
      await bumpRevision(transaction, markerRef, marker);
    });

    return {
      checkoutUrl: checkout.redirect_url,
      providerOrderId,
      paymentStatus: "Menunggu Verifikasi",
    };
  },
);

exports.confirmCashPayment = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Silakan login terlebih dahulu.");
  }
  if ((await userRole(request.auth.uid)) !== "admin") {
    throw new HttpsError(
      "permission-denied",
      "Hanya admin yang dapat mengonfirmasi penerimaan tunai.",
    );
  }

  const orderId = request.data?.orderId;
  if (typeof orderId !== "string" || orderId.length === 0) {
    throw new HttpsError("invalid-argument", "Nomor pesanan tidak valid.");
  }
  const orderRef = db.collection("orders").doc(orderId);
  const markerRef = db.collection("settings").doc("dataSync");
  await db.runTransaction(async (transaction) => {
    const orderSnapshot = await transaction.get(orderRef);
    const marker = await transaction.get(markerRef);
    if (!orderSnapshot.exists) {
      throw new HttpsError("not-found", "Pesanan tidak ditemukan.");
    }
    const order = orderSnapshot.data();
    const payments = Array.isArray(order.payments) ? order.payments : [];
    const balance = Number(order.total) - Number(order.paid);
    if (order.paymentMethod !== "Tunai" || order.status === "Pesanan Ditolak") {
      throw new HttpsError(
        "failed-precondition",
        "Pesanan ini tidak menunggu pembayaran tunai.",
      );
    }
    if (!Number.isSafeInteger(balance) || balance <= 0) {
      throw new HttpsError("failed-precondition", "Tagihan sudah lunas.");
    }
    if (
      payments.some(
        (payment) =>
          payment.method === "QRIS" &&
          payment.status === "Menunggu Verifikasi",
      )
    ) {
      throw new HttpsError(
        "failed-precondition",
        "Selesaikan atau batalkan checkout QRIS sebelum menerima tunai.",
      );
    }
    const now = new Date().toISOString();
    transaction.update(orderRef, {
      paid: Number(order.paid) + balance,
      payments: [
        ...payments,
        {
          amount: balance,
          method: "Tunai",
          paidAt: now,
          status: "Lunas",
          providerOrderId: null,
          transactionId: null,
          checkoutUrl: null,
        },
      ],
    });
    await bumpRevision(transaction, markerRef, marker);
  });
  return { paymentStatus: "Lunas" };
});

exports.midtransNotification = onRequest(
  { secrets: [midtransServerKey] },
  async (request, response) => {
    if (request.method !== "POST") {
      response.status(405).send("Method not allowed");
      return;
    }
    const notification = request.body;
    const { order_id: providerOrderId, status_code, gross_amount, signature_key } =
      notification || {};
    if (
      typeof providerOrderId !== "string" ||
      typeof status_code !== "string" ||
      typeof gross_amount !== "string" ||
      typeof signature_key !== "string"
    ) {
      response.status(400).send("Invalid notification");
      return;
    }

    const serverKey = midtransServerKey.value();
    const expectedSignature = crypto
      .createHash("sha512")
      .update(`${providerOrderId}${status_code}${gross_amount}${serverKey}`)
      .digest("hex");
    const actual = Buffer.from(signature_key, "utf8");
    const expected = Buffer.from(expectedSignature, "utf8");
    if (
      actual.length !== expected.length ||
      !crypto.timingSafeEqual(actual, expected)
    ) {
      response.status(401).send("Invalid signature");
      return;
    }

    const orderId = providerOrderId.split("--")[0];
    if (!orderId) {
      response.status(400).send("Invalid order id");
      return;
    }

    try {
      const providerStatus = await midtransRequest(
        `/v2/${encodeURIComponent(providerOrderId)}/status`,
        serverKey,
      );
      const orderRef = db.collection("orders").doc(orderId);
      const markerRef = db.collection("settings").doc("dataSync");
      await db.runTransaction(async (transaction) => {
        const orderSnapshot = await transaction.get(orderRef);
        const marker = await transaction.get(markerRef);
        if (!orderSnapshot.exists) return;
        const order = orderSnapshot.data();
        const payments = Array.isArray(order.payments) ? order.payments : [];
        const paymentIndex = payments.findIndex(
          (payment) => payment.providerOrderId === providerOrderId,
        );
        if (paymentIndex < 0) return;
        const payment = payments[paymentIndex];
        const providerAmount = Number(providerStatus.gross_amount);
        if (
          providerStatus.order_id !== providerOrderId ||
          providerAmount !== payment.amount
        ) {
          throw new Error("Midtrans transaction amount or order id mismatch");
        }

        const successful =
          providerStatus.transaction_status === "settlement" ||
          (providerStatus.transaction_status === "capture" &&
            providerStatus.fraud_status === "accept");
        const failed = ["deny", "cancel", "expire"].includes(
          providerStatus.transaction_status,
        );
        if (!successful && !failed) return;
        if (payment.status !== "Menunggu Verifikasi") return;

        const updatedPayments = [...payments];
        updatedPayments[paymentIndex] = {
          ...payment,
          status: successful ? "Lunas" : "Belum Dibayar",
          transactionId:
            providerStatus.transaction_id ||
            notification.transaction_id ||
            null,
          paidAt: successful
            ? providerStatus.settlement_time || new Date().toISOString()
            : payment.paidAt,
        };
        const changes = { payments: updatedPayments };
        if (successful) {
          const balance = Number(order.total) - Number(order.paid);
          if (payment.amount > balance) {
            throw new Error("Midtrans payment exceeds the outstanding balance");
          }
          changes.paid = Number(order.paid) + payment.amount;
        }
        transaction.update(orderRef, changes);
        await bumpRevision(transaction, markerRef, marker);
      });
      response.status(200).send("OK");
    } catch (error) {
      console.error("Could not process Midtrans notification", error);
      response.status(500).send("Notification processing failed");
    }
  },
);
