// Web push for Tewekay Profile.
//
// This file is hand-written on purpose. Flutter's own `flutter_service_worker.js`
// is a self-unregistering stub, and `firebase_messaging` on the web will not
// deliver a background message without a service worker at exactly this name
// at the origin root. Nothing imports it; the browser fetches it by convention.
//
// The config below is the *web* half of lib/firebase_options.dart and has to
// be repeated here, because a service worker cannot read the Dart app's
// memory. If firebase_options.dart ever changes, change this too. These values
// are public by design — a web API key identifies the project, it does not
// authorise anything. The security boundary is firestore.rules.

importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyCJsPTMc_tXl-0T9p_0lW_UZxolGPWtmb0',
  appId: '1:23483391563:web:294f314eba5955ee4577ce',
  messagingSenderId: '23483391563',
  projectId: 'mystic-ledger-estates',
  authDomain: 'mystic-ledger-estates.firebaseapp.com',
  storageBucket: 'mystic-ledger-estates.firebasestorage.app',
});

const messaging = firebase.messaging();

// Only reached when the tab is closed or in the background; a message arriving
// while the app is open goes to the Dart side instead.
messaging.onBackgroundMessage((message) => {
  const n = message.notification ?? {};
  const data = message.data ?? {};
  self.registration.showNotification(n.title ?? 'Tewekay Profile', {
    body: n.body ?? '',
    icon: '/app/icons/Icon-192.png',
    badge: '/app/icons/Icon-192.png',
    tag: data.kind && data.id ? `${data.kind}_${data.id}` : undefined,
    data,
  });
});

// Tapping it should land on the app, reusing an open tab rather than piling up
// new ones. The app lives under /app/ on the live site.
self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const target = new URL('/app/', self.location.origin).href;
  event.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((windows) => {
      for (const w of windows) {
        if (w.url.startsWith(target) && 'focus' in w) return w.focus();
      }
      return self.clients.openWindow(target);
    }),
  );
});
