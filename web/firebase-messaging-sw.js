// Give the service worker access to Firebase Messaging.
// Note that you can only use Firebase Messaging here. Other Firebase libraries
// are not available in the service worker.
importScripts('https://www.gstatic.com/firebasejs/10.13.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.13.2/firebase-messaging-compat.js');

// Initialize the Firebase app in the service worker by passing in
// your app's Firebase config object.
firebase.initializeApp({
  apiKey: "AIzaSyC8Fr6z_8gWuaTD2ohGzTd5bBUeyRMB2Xc",
  authDomain: "poultry-66413.firebaseapp.com",
  projectId: "poultry-66413",
  storageBucket: "poultry-66413.firebasestorage.app",
  messagingSenderId: "199739915127",
  appId: "1:199739915127:web:6de410d3d5883c5fb73f72",
  measurementId: "G-QGSLFVTZ72"
});

// Retrieve an instance of Firebase Messaging so that it can handle
// background messages.
const messaging = firebase.messaging();

// Optional: customize how background notifications are displayed.
messaging.onBackgroundMessage((payload) => {
  console.log('[firebase-messaging-sw.js] Received background message ', payload);

  const notificationTitle = payload.notification?.title || 'jagadeesh Poultry';
  const notificationOptions = {
    body: payload.notification?.body || '',
    icon: '/icons/Icon-192.png',
  };

  self.registration.showNotification(notificationTitle, notificationOptions);
});
