import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import statusForCase from '@salesforce/apex/OrderService.statusForCase';
import ORDER_FIELD from '@salesforce/schema/Case.Order_Request__c';

export default class OrderStatus extends LightningElement {
    // Salesforce fills this in automatically on a record page.
    @api recordId;

    result;
    errorMessage;
    isLoading = false;

    // Remembers the last order we loaded, so we only reload when the order changes.
    linkedOrderId;

    // Reactive: runs when the Case loads or when its Order Request field changes.
    @wire(getRecord, { recordId: '$recordId', fields: [ORDER_FIELD] })
    wiredCase({ data, error }) {
        if (data) {
            const orderId = getFieldValue(data, ORDER_FIELD);
            if (orderId !== this.linkedOrderId) {
                this.linkedOrderId = orderId;
                this.loadStatus();
            }
        } else if (error) {
            this.result = undefined;
            this.errorMessage = this.reduceError(error);
        }
    }

    async loadStatus() {
        if (!this.recordId) {
            return;
        }
        this.isLoading = true;
        this.errorMessage = undefined;
        try {
            this.result = await statusForCase({ caseId: this.recordId });
        } catch (error) {
            this.result = undefined;
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isLoading = false;
        }
    }

    handleRefresh() {
        this.loadStatus();
    }

    get orderFound() {
        return this.result?.found === true;
    }

    get badgeClass() {
        return this.result?.isProblem
            ? 'slds-badge slds-theme_warning'
            : 'slds-badge slds-theme_success';
    }

    reduceError(error) {
        return error?.body?.message || error?.message || 'Something went wrong.';
    }
}