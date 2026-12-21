export type DemoRole = "donor" | "ngo" | "volunteer" | "admin";
export type DonationStatus = "available" | "partial" | "allocated" | "picked_up" | "delivered";
export type DeliveryStatus = "offered" | "accepted" | "picked_up" | "delivered" | "received";
export interface Donation { id:string; donor:string; title:string; category:string; meals:number; preparedAt:string; expiresAt:string; allergens:string; address:string; safe:boolean; status:DonationStatus; allocations:Allocation[] }
export interface Allocation { id:string; ngo:string; meals:number; status:DeliveryStatus; volunteer?:string }
export interface DemoState { donations:Donation[] }
export const initialState:DemoState={donations:[]};
export const roles:DemoRole[]=["donor","ngo","volunteer","admin"];
const key="foodrescue-demo-v1";
export function readState():DemoState { try { const raw=localStorage.getItem(key); if(!raw)return initialState; const value:unknown=JSON.parse(raw); if(!value||typeof value!=="object"||!Array.isArray((value as DemoState).donations))return initialState; return value as DemoState; } catch { return initialState; } }
export function saveState(value:DemoState){localStorage.setItem(key,JSON.stringify(value));}
export function remaining(d:Donation){return d.meals-d.allocations.reduce((n,a)=>n+a.meals,0)}
export function addDonation(s:DemoState,input:Omit<Donation,"id"|"status"|"allocations">):DemoState{return {donations:[{...input,id:crypto.randomUUID(),status:"available",allocations:[]},...s.donations]}}
export function claim(s:DemoState,id:string,ngo:string,meals:number):DemoState{return {donations:s.donations.map(d=>{if(d.id!==id) return d;const left=remaining(d);if(!Number.isInteger(meals)||meals<1||meals>left||!d.safe||new Date(d.expiresAt)<=new Date())throw new Error("That quantity is unavailable or the donation is expired/unsafe.");const allocations=[...d.allocations,{id:crypto.randomUUID(),ngo,meals,status:"offered" as const}];const status=remaining({...d,allocations})===0?"allocated":"partial";return {...d,allocations,status}})}}
export function updateDelivery(s:DemoState,id:string,allocationId:string,step:DeliveryStatus,actor:string):DemoState{return {donations:s.donations.map(d=>{const allocations=d.allocations.map(a=>a.id===allocationId?{...a,status:step,...(step==="accepted"?{volunteer:actor}:{})}:a);return {...d,allocations,status:allocations.length>0&&allocations.every(a=>a.status==="received")?"delivered":d.status}})}}
export function completedMeals(s:DemoState){return s.donations.reduce((n,d)=>n+d.allocations.filter(a=>a.status==="received").reduce((x,a)=>x+a.meals,0),0)}
