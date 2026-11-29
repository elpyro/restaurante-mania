import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';

initializeApp({ projectId: 'restaurante-mania-e47a0' });
for (const email of [
  'castellanoseloy@gmail.com',
  'ecbt9@gmail.com',
  'ecbt9claret@gmail.com',
]) {
  try {
    const user = await getAuth().getUserByEmail(email);
    console.log(`${email} -> ${user.uid}`);
  } catch (error) {
    console.log(`${email} -> ERROR ${error.code ?? error.message}`);
  }
}
