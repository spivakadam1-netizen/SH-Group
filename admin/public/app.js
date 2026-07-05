import { initializeApp } from "https://www.gstatic.com/firebasejs/11.6.0/firebase-app.js";
import {
  browserSessionPersistence,
  getAuth,
  getIdTokenResult,
  GoogleAuthProvider,
  setPersistence,
  signInWithPopup,
  signOut,
} from "https://www.gstatic.com/firebasejs/11.6.0/firebase-auth.js";
import { getFunctions, httpsCallable } from "https://www.gstatic.com/firebasejs/11.6.0/firebase-functions.js";

const firebaseConfig = {
  apiKey: "AIzaSyAZrVEAcuR2H8T2P6cwsSsRPm1ll0LgOKQ",
  authDomain: "israela-2e902.firebaseapp.com",
  projectId: "israela-2e902",
  storageBucket: "israela-2e902.firebasestorage.app",
  messagingSenderId: "915116965269",
  appId: "1:915116965269:web:90cb2efd16ebe8fdd78a9c",
};

const app = initializeApp(firebaseConfig);
const auth = getAuth(app);
const functions = getFunctions(app, "us-central1");

const loginSection = document.getElementById("login-section");
const reviewsSection = document.getElementById("reviews-section");
const googleLoginButton = document.getElementById("google-login-button");
const loginError = document.getElementById("login-error");
const reviewsList = document.getElementById("reviews-list");
const reviewsStatus = document.getElementById("reviews-status");
const refreshButton = document.getElementById("refresh-button");
const logoutButton = document.getElementById("logout-button");

const authorizeWebOperator = httpsCallable(functions, "authorizeWebOperator");
const listPendingIdentityReviews = httpsCallable(functions, "listPendingIdentityReviews");
const reviewIdentity = httpsCallable(functions, "reviewIdentity");

googleLoginButton.addEventListener("click", loginWithGoogle);
refreshButton.addEventListener("click", loadReviews);
logoutButton.addEventListener("click", logout);

auth.onAuthStateChanged(async (user) => {
  if (user) {
    try {
      let token = await getIdTokenResult(user);
      if (token.claims.operator !== true || token.claims.adminPortal !== true) {
        await authorizeWebOperator({});
        token = await getIdTokenResult(user, true);
      }

      if (token.claims.operator !== true || token.claims.adminPortal !== true) {
        throw new Error("לא התקבלה הרשאת מפעיל.");
      }

      loginSection.classList.add("hidden");
      reviewsSection.classList.remove("hidden");
      await loadReviews();
    } catch (error) {
      loginError.textContent = readableError(error, "החשבון אינו מורשה לניהול.");
      loginError.classList.remove("hidden");
      await signOut(auth);
    }
  } else {
    loginSection.classList.remove("hidden");
    reviewsSection.classList.add("hidden");
  }
});

async function loginWithGoogle() {
  loginError.classList.add("hidden");
  googleLoginButton.disabled = true;

  try {
    await setPersistence(auth, browserSessionPersistence);
    const provider = new GoogleAuthProvider();
    provider.setCustomParameters({ prompt: "select_account" });
    await signInWithPopup(auth, provider);
  } catch (error) {
    loginError.textContent = readableError(error, "הכניסה נכשלה.");
    loginError.classList.remove("hidden");
  } finally {
    googleLoginButton.disabled = false;
  }
}

async function loadReviews() {
  reviewsStatus.textContent = "טוען...";
  reviewsList.replaceChildren();

  try {
    const result = await listPendingIdentityReviews({});
    const reviews = result.data?.reviews || [];

    if (reviews.length === 0) {
      reviewsStatus.textContent = "אין משתמשים שממתינים לאישור.";
      return;
    }

    reviewsStatus.textContent = `${reviews.length} בקשות ממתינות`;
    reviews.forEach((review) => {
      reviewsList.appendChild(renderReviewCard(review));
    });

    reviewsList.querySelectorAll("[data-action]").forEach((button) => {
      button.addEventListener("click", async () => {
        const userId = button.dataset.userId;
        const approved = button.dataset.action === "approve";
        const actionText = approved ? "לאשר" : "לדחות";
        if (!window.confirm(`האם ${actionText} את המשתמש? הפעולה תירשם ותמונת המסמך תימחק.`)) {
          return;
        }
        button.disabled = true;
        try {
          await reviewIdentity({ userId, approved });
          await loadReviews();
        } catch (error) {
          alert(error.message || "שגיאה בעדכון");
          button.disabled = false;
        }
      });
    });
  } catch (error) {
    reviewsStatus.textContent = error.message || "שגיאה בטעינה";
  }
}

function renderReviewCard(review) {
  const article = document.createElement("article");
  article.className = "review-card";

  const fullName = `${review.firstName || ""} ${review.lastName || ""}`.trim() || "משתמש";

  const title = document.createElement("h3");
  title.textContent = fullName;
  article.appendChild(title);

  article.appendChild(createParagraph(`טלפון: ${review.phone || "-"}`));
  article.appendChild(createParagraph(`אימייל: ${review.email || "-"}`));
  article.appendChild(createParagraph(`אזור: ${review.lastKnownArea || "-"}`));

  if (review.imageURL) {
    const image = document.createElement("img");
    image.alt = "מסמך זהות";
    image.src = review.imageURL;
    image.referrerPolicy = "no-referrer";
    article.appendChild(image);
  } else {
    article.appendChild(createParagraph("לא נמצאה תמונת מסמך"));
  }

  const actions = document.createElement("div");
  actions.className = "actions";

  const approveButton = document.createElement("button");
  approveButton.className = "approve";
  approveButton.dataset.action = "approve";
  approveButton.dataset.userId = review.userId;
  approveButton.textContent = "אשר";

  const rejectButton = document.createElement("button");
  rejectButton.className = "reject";
  rejectButton.dataset.action = "reject";
  rejectButton.dataset.userId = review.userId;
  rejectButton.textContent = "דחה";

  actions.appendChild(approveButton);
  actions.appendChild(rejectButton);
  article.appendChild(actions);

  return article;
}

function createParagraph(text) {
  const paragraph = document.createElement("p");
  paragraph.textContent = text;
  return paragraph;
}

async function logout() {
  await signOut(auth);
}

function readableError(error, fallback) {
  const message = String(error?.message || "");
  const marker = message.lastIndexOf(":");
  return marker >= 0 ? message.slice(marker + 1).trim() : (message || fallback);
}
