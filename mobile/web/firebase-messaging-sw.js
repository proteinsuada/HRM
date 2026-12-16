/* Keep the compat SDK version aligned with firebase_core_web. */
// Register before Firebase's own click handler so a click opens the correct HRM page.
self.addEventListener('notificationclick', (event) => {
  const data = event.notification.data?.FCM_MSG?.data;
  const parameter = data?.kind === 'requestApproval' ? 'request' : data?.kind === 'training' ? 'training' : null;
  const target = data?.kind === 'requestApproval' ? data.request_id : data?.course_id;
  if (!parameter || !/^[a-f0-9-]{36}$/.test(target || '')) return;
  event.stopImmediatePropagation();
  event.notification.close();
  const destination = new URL('./', self.location.href);
  destination.searchParams.set(parameter, target);
  if (/^[a-f0-9-]{36}$/.test(data.notification_id || '')) {
    destination.searchParams.set('notification', data.notification_id);
  }
  event.waitUntil(clients.openWindow(destination.href));
});
importScripts('https://www.gstatic.com/firebasejs/13.1.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/13.1.0/firebase-messaging-compat.js');
firebase.initializeApp({
  apiKey: 'AIzaSyA7tNF70QkMkqPgsfgGsNZi4dNXkNB6Rsc',
  appId: '1:597978175435:web:956fcba455394587d5884e',
  messagingSenderId: '597978175435',
  projectId: 'hrm-datn-640d8',
  authDomain: 'hrm-datn-640d8.firebaseapp.com',
});
firebase.messaging();
