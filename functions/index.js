const { onDocumentCreated, onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { onCall } = require("firebase-functions/v2/https");
const admin = require("firebase-admin");

if (admin.apps.length === 0) {
    admin.initializeApp();
}

// ==========================
// Haversine Formula for distance calculation
// ==========================
function getDistance(lat1, lon1, lat2, lon2) {
    const p = 0.017453292519943295;
    const c = Math.cos;
    const a = 0.5 - c((lat2 - lat1) * p)/2 +
              c(lat1 * p) * c(lat2 * p) * (1 - c((lon2 - lon1) * p))/2;
    return 12742 * Math.asin(Math.sqrt(a));
}

// ==========================
// Messages Localization
// ==========================
const MESSAGES = {
    ar: {
        new_order_title: 'طلب جديد متاح! 🔥',
        new_order_body: (earnings, distance, vehicle) => `طلب ${vehicle} يبعد عنك ${distance.toFixed(1)} كم. ربحك: ${earnings.toFixed(2)} ريال`,
        order_update_title: "تحديث في طلبك",
        status_accepted_by_driver: "تم قبول طلبك، بانتظار إتمام عملية الدفع.",
        status_on_way: "السائق الآن في الطريق إلى موقع التحميل.",
        status_driver_arrived: "وصل السائق إلى موقع التحميل المحدد.",
        status_loading: "بدأت عملية تحميل البضاعة الآن.",
        status_at_dropoff: "وصل السائق إلى نقطة التنزيل.",
        status_unloading: "بدأ السائق في عملية تنزيل الحمولة الآن.",
        status_driver_completed: "أنهى السائق الطلب، يرجى تأكيد الاستلام من التطبيق.",
        status_completed: "تم إكمال الطلب بنجاح. شكراً لثقتك بنا!",
        status_cancelled: "تم إلغاء الطلب الخاص بك.",
        order_cancel_title: "إلغاء الطلب",
        order_cancel_body: (orderId) => `للأسف، قام العميل بإلغاء الطلب رقم #${orderId}`,
        wallet_deposit_title: 'تم إيداع أرباح جديدة 💰',
        wallet_deposit_body: (amount, orderId) => `تم إضافة ${amount.toFixed(2)} ريال لمحفظتك من الطلب رقم ${orderId}`,
        wallet_tx_title: (orderId) => `أرباح الطلب رقم ${orderId}`,
        manual_deposit_title: "تم إضافة رصيد لمحفظتك! 💰",
        manual_deposit_body: (amount, desc) => desc || `تم إيداع ${amount} ريال بنجاح إلى حسابك.`,
        general_topup_title: "رصيد جديد في محفظتك! 💰",
        general_topup_body: (amount) => `تم إضافة ${amount} ريال بنجاح إلى حسابك.`,
        radius_expansion_title: "توسع نطاق البحث! 🚛",
        radius_expansion_body: (distance) => `طلب جديد متاح الآن في منطقتك على بعد ${distance.toFixed(1)} كم`,
        referral_reward_title: "مكافأة إحالة! 🎁",
        referral_reward_body: (amount) => `مبروك! حصلت على ${amount} ريال في محفظتك بسبب إحالة ناجحة.`,
        driver_approved_title: "تم تفعيل حسابك بنجاح! 🎉",
        driver_approved_body: "أهلاً بك في فريق نقلي. يمكنك الآن البدء باستقبال الطلبات وتحقيق الأرباح."
    },
    en: {
        new_order_title: 'New Order Available! 🔥',
        new_order_body: (earnings, distance, vehicle) => `${vehicle} order ${distance.toFixed(1)} km away. Profit: ${earnings.toFixed(2)} SAR`,
        order_update_title: "Order Update",
        status_accepted_by_driver: "Your order has been accepted, awaiting payment.",
        status_on_way: "The driver is on the way to the pickup location.",
        status_driver_arrived: "The driver has arrived at the pickup location.",
        status_loading: "Loading process has started.",
        status_at_dropoff: "The driver has arrived at the drop-off point.",
        status_unloading: "The driver has started unloading.",
        status_driver_completed: "The driver completed the order, please confirm receipt in the app.",
        status_completed: "Order completed successfully. Thank you!",
        status_cancelled: "Your order has been cancelled.",
        order_cancel_title: "Order Cancelled",
        order_cancel_body: (orderId) => `Unfortunately, the customer cancelled order #${orderId}`,
        wallet_deposit_title: 'New earnings deposited 💰',
        wallet_deposit_body: (amount, orderId) => `${amount.toFixed(2)} SAR has been added to your wallet from order #${orderId}`,
        wallet_tx_title: (orderId) => `Earnings for Order #${orderId}`,
        manual_deposit_title: "New balance in your wallet! 💰",
        manual_deposit_body: (amount, desc) => desc || `${amount} SAR has been successfully added to your account.`,
        general_topup_title: "New balance in your wallet! 💰",
        general_topup_body: (amount) => `${amount} SAR has been successfully added to your account.`,
        radius_expansion_title: "Search range expanded! 🚛",
        radius_expansion_body: (distance) => `A new order is now available in your area ${distance.toFixed(1)} km away`,
        referral_reward_title: "Referral Reward! 🎁",
        referral_reward_body: (amount) => `Congrats! You received ${amount} SAR in your wallet for a successful referral.`,
        driver_approved_title: "Account Activated! 🎉",
        driver_approved_body: "Welcome to Naqle team. You can now start receiving orders and earning profit."
    }
};

// ==========================
// Users & Drivers Creation
// ==========================
exports.onUserCreated = onDocumentCreated("users/{userId}", async (event) => {
    const userData = event.data.data();
    if (!userData) return null;

    const referralCode = Math.random().toString(36).substring(2,8).toUpperCase();
    return event.data.ref.update({
        referralCode,
        language: userData.language || 'ar',
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        walletBalance: 0
    });
});

exports.onDriverCreated = onDocumentCreated("drivers/{driverId}", async (event) => {
    const driverData = event.data.data();
    if (!driverData) return null;

    const referralCode = Math.random().toString(36).substring(2,8).toUpperCase();
    return event.data.ref.update({
        activeVehicleType: driverData.activeVehicleType || { base_price: 0, name: "" },
        carPlate: driverData.carPlate || "",
        carPlateDetails: driverData.carPlateDetails || { arabic: "", english: "", numbers: "" },
        completedOrdersCount: 0,
        contactNumber: driverData.contactNumber || "",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        driverId: event.params.driverId,
        fcmToken: driverData.fcmToken || "",
        fullName: driverData.fullName || "",
        hasCompletedFirstOrder: false,
        idNumber: driverData.idNumber || "",
        images: driverData.images || { profile: "", id_card: "", license: "", registration: "", car_front: "", car_back: "", car_right: "", car_left: "", plate: "" },
        isApproved: false,
        isOnline: false,
        language: driverData.language || 'ar',
        lastLocationUpdate: admin.firestore.FieldValue.serverTimestamp(),
        lastStatusUpdate: admin.firestore.FieldValue.serverTimestamp(),
        lastWalletUpdate: admin.firestore.FieldValue.serverTimestamp(),
        lat: driverData.lat || 0,
        lng: driverData.lng || 0,
        missedOrdersCount: 0,
        nationality: driverData.nationality || "",
        phoneNumber: driverData.phoneNumber || "",
        rating: 5.0,
        ratingsCount: 0,
        referralCode,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        vehicleType: driverData.vehicleType || { base_price: 0, icon: "", name: "" },
        walletBalance: 0,
        whatsappNumber: driverData.whatsappNumber || "",
        referredBy: driverData.referredBy || null,
        rejectionCount: 0,
        selectedCategories: driverData.selectedCategories || [],
        serviceScope: driverData.serviceScope || "internal",
        tier: driverData.tier || { bonus: 0, color: "#808080", name: "Standard" },
        totalEarnings: 0
    });
});

// ==========================
// Driver Approval Notification
// ==========================
exports.onDriverUpdated = onDocumentUpdated("drivers/{driverId}", async (event) => {
    const newData = event.data.after.data();
    const oldData = event.data.before.data();
    if (newData.isApproved && !oldData.isApproved) {
        const lang = newData.language || 'ar';
        const msg = MESSAGES[lang] || MESSAGES['ar'];
        await admin.firestore().collection('notifications').add({
            title: msg.driver_approved_title,
            body: msg.driver_approved_body,
            target: `Driver_${event.params.driverId}`,
            type: 'admin',
            status: 'pending',
            createdAt: admin.firestore.FieldValue.serverTimestamp()
        });
    }
});

// ==========================
// Notifications Manager
// ==========================
exports.onNotificationCreated = onDocumentCreated("notifications/{docId}", async (event) => {
    const data = event.data.data();
    if (!data || data.status !== 'pending') return null;
    return processAndSendNotification(event.data.ref, data);
});

exports.onNotificationUpdated = onDocumentUpdated("notifications/{docId}", async (event) => {
    const newData = event.data.after.data();
    const oldData = event.data.before.data();
    if (newData.status === 'pending' && oldData.status !== 'pending') {
        return processAndSendNotification(event.data.after.ref, newData);
    }
});

async function processAndSendNotification(ref, data) {
    const target = data.target;
    let tokens = [];
    const db = admin.firestore();

    try {
        if (target === 'all') {
            const drivers = await db.collection('drivers').get();
            const users = await db.collection('users').get();
            drivers.forEach(doc => { if(doc.data().fcmToken) tokens.push(doc.data().fcmToken); });
            users.forEach(doc => { if(doc.data().fcmToken) tokens.push(doc.data().fcmToken); });
        }
        else if (target.startsWith('Driver_')) {
            const uid = target.replace('Driver_', '');
            const doc = await db.collection('drivers').doc(uid).get();
            if(doc.exists && doc.data().fcmToken) tokens.push(doc.data().fcmToken);
        }
        else if (target.startsWith('Customer_')) {
            const uid = target.replace('Customer_', '');
            const doc = await db.collection('users').doc(uid).get();
            if(doc.exists && doc.data().fcmToken) tokens.push(doc.data().fcmToken);
        }
        else if (data.fcmToken) {
            tokens.push(data.fcmToken);
        }

        const uniqueTokens = [...new Set(tokens)].filter(t => t && t.length > 5);

        if (uniqueTokens.length > 0) {
            const chunks = [];
            for (let i = 0; i < uniqueTokens.length; i += 500) {
                chunks.push(uniqueTokens.slice(i, i + 500));
            }

            for (const chunk of chunks) {
                let channelId = "admin_notifications_channel";
                if (data.type === 'order') channelId = "driver_new_order_channel";
                else if (data.type === 'wallet') channelId = "driver_wallet_channel";
                else if (data.type === 'order_cancel') channelId = "driver_cancel_channel";

                const message = {
                    notification: {
                        title: data.title || "تنبيه من نقلي",
                        body: data.body || "",
                    },
                    android: {
                        priority: 'high',
                        notification: {
                            channelId: channelId,
                            clickAction: "FLUTTER_NOTIFICATION_CLICK",
                            visibility: 'public',
                            priority: 'high',
                            sound: 'default'
                        },
                    },
                    data: {
                        type: data.type || "admin",
                        orderId: data.orderId || "",
                        android_channel_id: channelId,
                        click_action: "FLUTTER_NOTIFICATION_CLICK"
                    },
                    tokens: chunk,
                };
                await admin.messaging().sendEachForMulticast(message);
            }
            return ref.update({
                status: 'sent',
                sentAt: admin.firestore.FieldValue.serverTimestamp(),
                recipientCount: uniqueTokens.length
            });
        } else {
            return ref.update({ status: 'no_tokens_found', updatedAt: admin.firestore.FieldValue.serverTimestamp() });
        }
    } catch (error) {
        console.error("FCM System Error:", error);
        return ref.update({ status: 'failed', error: error.message });
    }
}

// ==========================
// Orders Lifecycle & Notifications
// ==========================
exports.onOrderCreated = onDocumentCreated("orders/{orderId}", async (event) => {
    const orderData = event.data.data();
    if (!orderData) return null;
    const orderId = event.params.orderId;

    try {
        const settingsDoc = await admin.firestore().collection('settings').doc('admin_settings').get();
        const commissionRate = settingsDoc.exists ? settingsDoc.data().commissionRate || 0 : 0;
        const subtotal = orderData.subtotal || 0;
        const commissionAmount = (subtotal * commissionRate)/100;
        const driverEarnings = subtotal - commissionAmount;

        await event.data.ref.update({
            driverEarnings,
            commissionRate,
            commissionAmount
        });

        // Notify eligible online drivers within radius
        const pickup = orderData.pickupLocations[0];
        const driversSnapshot = await admin.firestore().collection('drivers')
            .where("isOnline","==",true)
            .where("activeVehicleType.name","==",orderData.vehicleName)
            .get();

        const batch = admin.firestore().batch();
        driversSnapshot.forEach(doc => {
            const driver = doc.data();
            if (driver.fcmToken && driver.lat && driver.lng) {
                const dist = getDistance(pickup.lat, pickup.lng, driver.lat, driver.lng);
                if (dist <= (orderData.searchRadiusKm || 5.0)) {
                    const lang = driver.language || 'ar';
                    const msg = MESSAGES[lang] || MESSAGES['ar'];
                    const notifRef = admin.firestore().collection("notifications").doc();
                    batch.set(notifRef, {
                        title: msg.new_order_title,
                        body: msg.new_order_body(driverEarnings, dist, orderData.vehicleName),
                        target: `Driver_${doc.id}`,
                        type: 'order',
                        orderId,
                        status: 'pending',
                        createdAt: admin.firestore.FieldValue.serverTimestamp()
                    });
                }
            }
        });
        await batch.commit();
    } catch(e){ console.error(e); }
});

exports.onOrderUpdated = onDocumentUpdated("orders/{orderId}", async (event) => {
    const newData = event.data.after.data();
    const oldData = event.data.before.data();
    if (newData.status !== oldData.status) {
        const userDoc = await admin.firestore().collection('users').doc(newData.userId).get();
        const lang = userDoc.exists ? (userDoc.data().language || 'ar') : 'ar';
        const msg = MESSAGES[lang] || MESSAGES['ar'];
        await admin.firestore().collection('notifications').add({
            title: msg.order_update_title,
            body: msg[`status_${newData.status}`] || "تحديث جديد",
            target: `Customer_${newData.userId}`,
            type: 'order_update',
            orderId: event.params.orderId,
            status: 'pending',
            createdAt: admin.firestore.FieldValue.serverTimestamp()
        });

        if (newData.status === 'completed') {
            await handleOrderCompletion(event.params.orderId, newData);
            await checkReferralRewards(newData.userId,'customer');
            if(newData.driverId) await checkReferralRewards(newData.driverId,'driver');
        }
    }
});

// ==========================
// Handle Order Completion & Wallet
// ==========================
async function handleOrderCompletion(orderId, orderData){
    if(!orderData.driverId) return;
    const driverRef = admin.firestore().collection('drivers').doc(orderData.driverId);
    let earnings = orderData.driverEarnings||0;

    await admin.firestore().runTransaction(async (t)=>{
        const dDoc = await t.get(driverRef);
        if(!dDoc.exists) return;
        const dData = dDoc.data();
        const newBalance = (dData.walletBalance||0)+earnings;
        const lang = dData.language||'ar';
        const msg = MESSAGES[lang] || MESSAGES['ar'];

        t.update(driverRef,{
            walletBalance: newBalance,
            completedOrdersCount: (dData.completedOrdersCount||0)+1,
            totalEarnings: (dData.totalEarnings||0)+earnings,
            lastWalletUpdate: admin.firestore.FieldValue.serverTimestamp(),
            hasCompletedFirstOrder:true,
            updatedAt: admin.firestore.FieldValue.serverTimestamp()
        });

        t.set(driverRef.collection('Wallet_states').doc(),{
            Amount: earnings,
            Balance_after: newBalance,
            method: orderData.paymentMethod||'wallet',
            title: lang==='en' ? `Order #${orderId} Earnings` : `أرباح الطلب رقم ${orderId}`,
            Timestamp: admin.firestore.FieldValue.serverTimestamp(),
            type:'credit',
            OrderId: orderId
        });

        t.set(driverRef.collection('wallet_transactions').doc(),{
            amount: earnings,
            type:'credit',
            title: lang==='en' ? `Order #${orderId} Earnings` : `أرباح الطلب رقم ${orderId}`,
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            orderId: orderId
        });

        // Add Notification for the deposit
        const notifRef = admin.firestore().collection("notifications").doc();
        t.set(notifRef, {
            title: msg.wallet_deposit_title,
            body: msg.wallet_deposit_body(earnings, orderId),
            target: `Driver_${orderData.driverId}`,
            type: 'wallet',
            status: 'pending',
            createdAt: admin.firestore.FieldValue.serverTimestamp()
        });
    });
}

// ==========================
// Ratings Management
// ==========================
exports.onRatingCreated = onDocumentCreated("ratings/{ratingId}", async (event) => {
    const ratingData = event.data.data();
    if (!ratingData || !ratingData.driverId) return null;

    const driverRef = admin.firestore().collection('drivers').doc(ratingData.driverId);

    return admin.firestore().runTransaction(async (t) => {
        const dDoc = await t.get(driverRef);
        if (!dDoc.exists) return;
        const dData = dDoc.data();

        const currentRating = dData.rating || 5.0;
        const currentCount = dData.ratingsCount || 0;
        const newRatingValue = ratingData.rating || 0;

        const newCount = currentCount + 1;
        const newRating = ((currentRating * currentCount) + newRatingValue) / newCount;

        t.update(driverRef, {
            rating: parseFloat(newRating.toFixed(1)),
            ratingsCount: newCount,
            updatedAt: admin.firestore.FieldValue.serverTimestamp()
        });
    });
});

async function checkReferralRewards(uid, type) {
    console.log(`Checking referral rewards for ${type} ${uid}`);
}

// دالة طلب سحب رصيد من المحفظة
exports.requestWithdrawal = onCall(async (request) => {
    const { amount, iban, bankName, fullName } = request.data;
    const uid = request.auth.uid; // معرف السائق من التوثيق

    if (!uid) {
        throw new Error("يجب تسجيل الدخول أولاً");
    }

    try {
        const driverRef = admin.firestore().collection('drivers').doc(uid);
        const driverDoc = await driverRef.get();

        if (!driverDoc.exists) {
            throw new Error("حساب السائق غير موجود");
        }

        const balance = driverDoc.data().walletBalance || 0;

        if (balance < amount) {
            throw new Error("رصيدك الحالي غير كافٍ لإتمام عملية السحب");
        }

        // إنشاء طلب سحب جديد في Firestore
        await admin.firestore().collection('withdrawal_requests').add({
            driverId: uid,
            driverName: fullName || driverDoc.data().fullName,
            amount: amount,
            iban: iban,
            bankName: bankName,
            status: 'pending', // بانتظار موافقة الإدارة
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp()
        });

        return { success: true, message: "تم إرسال طلب السحب بنجاح" };

    } catch (error) {
        console.error("Withdrawal Error:", error.message);
        throw new Error(error.message);
    }
});
